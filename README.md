# MSG1500 5 GHz TX power fix (patched mt7615 kmod)

Raisecom **MSG1500 X.00** (ramips/mt7621, MT7615E) reports the EEPROM byte
`0x0f3` (`MT_EE_EXT_PA_5G_TARGET_POWER`) as `0x00`, which makes the mt76 driver
clamp 5 GHz TX power at ~7 dBm. This build applies the community fix from
openwrt/mt76 issue #804 / commit `c368f51`:

- `mt7615/eeprom.c`: stop returning the single external-PA target-power byte and
  always use the per-chain target-power table.
- `mt7615/init.c`: walk all chains on external-PA boards (invert condition).

2.4 GHz is untouched in principle (TSSI on), but verify after flashing.

## Files

- `patches/0202-wifi-mt76-mt7615-fix-extpa-txpower.patch` – driver patch.
- `.github/workflows/build-kmod.yml` – builds the kmod in GitHub Actions using
  the official 25.12.6 SDK (mt76 from the core `package/kernel/mt76` tree),
  then publishes `.apk` assets.
- `scripts/apply-on-router.sh` – installs the kmod on the router and reloads
  Wi-Fi with automatic rollback.

## 1. Build

```sh
cd msg1500-mt76-fix
git init
git add .
git commit -m "mt7615 ext-PA txpower kmod build for MSG1500"
# create an empty GitHub repo, then:
git remote add origin https://github.com/<user>/<repo>.git
git push -u origin main
```

Then: **Actions → build-kmod-mt7615-extpa → Run workflow**.

The run produces these assets (stable names, no version suffix):

- `kmod-mt7615-common.apk`  ← the one that matters
- `kmod-mt7615e.apk`
- `kmod-mt76-core.apk`
- `kmod-mt76-connac.apk`

They are available on the workflow run (artifact) and under **Releases** tag
`kmod-extpa-r4`.

## 2. Transfer to the router

From Termux, with the file downloaded on the phone:

```sh
termux-setup-storage
sshpass -p '<router-password>' scp ~/storage/downloads/kmod-mt7615-common.apk root@192.168.120.1:/tmp/
sshpass -p '<router-password>' scp scripts/apply-on-router.sh root@192.168.120.1:/tmp/
```

Or, if the repo is public, let the router download it directly:

```sh
wget -O /tmp/kmod-mt7615-common.apk <release-asset-url>
```

## 3. Apply (with rollback)

```sh
sh /tmp/apply-on-router.sh /tmp/kmod-mt7615-common.apk
```

It will:

1. Back up the current `mt7615*.ko` / `mt76*.ko` to `/root/wifi-kmod-backup`,
2. `apk add` the new package (aborts on kernel/ABI mismatch, nothing changed),
3. check the module `vermagic` against `uname -r`,
4. in a **detached** process: `wifi down` → unload modules → load new one →
   if `phy1` is missing, restore the backup modules and reload,
5. `wifi up` and log the resulting TX power.

Wi-Fi drops for ~20–40 s. Reconnect and inspect:

```sh
cat /root/kmod-apply.log
iwinfo phy1-ap0 info | grep -i txpower
iw phy phy1 info | grep -i txpower
```

Expected: 5 GHz rises from 7 dBm to roughly 18–20 dBm (regulatory cap still
applies).

## 4. Rollback manually

```sh
cp -af /root/wifi-kmod-backup/*.ko /lib/modules/$(uname -r)/
wifi reload
```

Or reinstall the official package from:

```
https://downloads.openwrt.org/releases/25.12.6/targets/ramips/mt7621/kmods/6.12.112-1-aa81475ddbdbcc69877f69037ae40cd8/
```

## Risk

`mt7615e` serves **both** radios. If the new module fails to load and the
automatic rollback also fails, Wi-Fi is gone and you need Ethernet/UART access.
The backup restore uses the exact original `.ko` bytes, so it should recover.
