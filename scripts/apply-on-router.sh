#!/bin/sh
# Apply patched mt7615 kmod on the router with automatic rollback.
# Run ON THE ROUTER:  sh /tmp/apply-on-router.sh /tmp/kmod-mt7615-common.apk
set -u

APK="${1:-/tmp/kmod-mt7615-common.apk}"
KVER="$(uname -r)"
MODDIR="/lib/modules/$KVER"
BK="/root/wifi-kmod-backup"
LOG="/root/kmod-apply.log"

exec >>"$LOG" 2>&1
echo "===== $(date) apply: $APK ====="

if [ ! -f "$APK" ]; then
	echo "ERROR: apk not found: $APK"
	exit 1
fi
if [ ! -d "$MODDIR" ]; then
	echo "ERROR: module dir not found: $MODDIR"
	exit 1
fi

mkdir -p "$BK"
# Back up the currently working modules once (do not overwrite a good backup)
for f in "$MODDIR"/mt7615*.ko "$MODDIR"/mt76*.ko; do
	[ -e "$f" ] || continue
	b="$BK/$(basename "$f")"
	[ -e "$b" ] || cp -a "$f" "$b"
done
echo "--- backup contents ---"
ls -l "$BK"

# Install the new package. apk will refuse on a kernel/abi mismatch, which is
# exactly what we want: nothing is touched if the package does not match.
echo "--- installing package ---"
if ! apk add --allow-untrusted --force-reinstall "$APK"; then
	echo "ERROR: apk install failed (kernel/abi mismatch?). Nothing changed."
	exit 1
fi

# Verify vermagic of the freshly installed module against the running kernel.
NEWVER="$(modinfo -F vermagic "$MODDIR/mt7615-common.ko" 2>/dev/null | cut -d' ' -f1)"
echo "kernel=$KVER new-module-vermagic=${NEWVER:-unknown}"
if [ -n "$NEWVER" ] && [ "$NEWVER" != "$KVER" ]; then
	echo "ERROR: vermagic mismatch. Restoring backup modules."
	cp -af "$BK"/*.ko "$MODDIR"/
	exit 1
fi

# Reload wifi in the background. 'wifi down' drops this SSH session, so the
# whole reload must survive as a detached process.
echo "--- scheduling detached reload with rollback ---"
nohup sh -c '
	KVER="$(uname -r)"
	MODDIR="/lib/modules/$KVER"
	BK="/root/wifi-kmod-backup"
	LOG="/root/kmod-apply.log"
	{
		echo "--- reload start $(date) ---"
		sleep 2
		wifi down
		sleep 4
		for m in mt7615e mt7615-common mt76-connac-lib mt76; do
			rmmod "$m" 2>/dev/null
		done
		sleep 1
		modprobe mt7615e
		sleep 5

		if iw dev 2>/dev/null | grep -q phy1; then
			echo "module load: OK"
		else
			echo "module load: FAILED -> rollback"
			cp -af "$BK"/*.ko "$MODDIR"/
			for m in mt7615e mt7615-common mt76-connac-lib mt76; do
				rmmod "$m" 2>/dev/null
			done
			sleep 1
			modprobe mt7615e
			sleep 3
		fi

		wifi up
		sleep 8
		echo "--- txpower after reload ---"
		for i in $(iw dev 2>/dev/null | awk "/Interface/{print \$2}"); do
			echo "$i: $(iw dev "$i" info 2>/dev/null | grep -i txpower)"
		done
		echo "--- reload done $(date) ---"
	} >>"$LOG" 2>&1
' >/dev/null 2>&1 &

echo "Reload scheduled. Your WiFi will drop for ~20-40s."
echo "After it returns:  ssh root@192.168.120.1 'cat $LOG'"
