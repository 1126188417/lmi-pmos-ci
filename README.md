# lmi-pmos-ci

English | [简体中文](README.zh-CN.md)

GitHub Actions automated build repository for **Redmi K30 Pro / POCO F2 Pro (`xiaomi-lmi`, SM8250)** running **postmarketOS + Phosh**.

## Status

- **Build #14** (`7b63b3d`): First successful full build (`1h 41m 29s`) — boots to Phosh on device and saves the `pmb-lmi-v3` cache (~322 MB). Initial OSK appeared garbled/squashed at the bottom due to `--no-recommends`.
- **Build #17** (`df1fd1a`): Verified fast build (`7m 24s`, cache hit) — adds `stevia` OSK, `font-cantarell`, `font-dejavu`, `font-noto-cjk`, and `openssh`; fixed restored cache key & directory permissions. Boots to Phosh when `boot-xiaomi-lmi.img` is flashed together with `rootfs-xiaomi-lmi.img`, but OSK did not appear.
- **Build #18** (`75283a3`): Verified fast build (`7m 23s`, cache hit, artifact `xiaomi-lmi-pmos-phosh-18`, `1.12 GB`) — bumps `device-xiaomi-lmi` to `pkgrel=13`, disables `fcitx5.desktop` autostart, and enables OpenRC `sshd` autostart by default. Boots to Phosh, **current blocker**: OSK (`stevia`) still does not appear (no bottom-right keyboard icon even with Accessibility → Screen Keyboard enabled).
- **Next step**: Connect via USB SSH (`ssh user@172.16.42.1`, password `147147`) to inspect `/usr/share/applications/sm.puri.OSK0.desktop`, running processes, and `stevia`/`phosh-osk-data-en` packages live without reflashing.

## What's Included

- Upstream base:
  - [`yuweiyuan8/pmaports`](https://github.com/yuweiyuan8/pmaports) (branch `nikroks/alioth`)
  - [`yuweiyuan8/linux`](https://github.com/yuweiyuan8/linux) (branch `v6.19`, `6.19.0-rc8-sm8250`)
- [`iurd/lmi-postmarketos`](https://github.com/iurd/lmi-postmarketos) overlays:
  - `linux-postmarketos-qcom-sm8250-lmi` (`pkgrel=3`: `qcom_fg` battery gauge + sound card `"lmi"` rename)
  - `device-xiaomi-lmi` (`pkgrel=13`: Chinese UI, `fcitx5` pinyin with `fcitx5.desktop` autostart disabled, `gmobile` rounded corners, 3× Phoc scale, ALSA UCM speaker/mic, nftables DHCP/mDNS, OpenRC `sshd` autostart enabled by default)
- Extra rootfs packages (`--add`): `eudev`, `stevia`, `font-cantarell`, `font-dejavu`, `font-noto-cjk`, `openssh`
- Workflow toggle (`build_mode`):
  - `full`: Builds kernel, firmware, and device packages from scratch and updates the GitHub Actions cache (`pmb-lmi-v3`).
  - `fast`: Reuses cached packages, signing keys, and ccache to rebuild and export the rootfs quickly (~7 min).

## Outputs

Each successful workflow run uploads an artifact (`xiaomi-lmi-pmos-phosh-<run>`) containing:

- `boot-xiaomi-lmi.img` (verified `< 128 MiB`, flash to `recovery`)
- `rootfs-xiaomi-lmi.img.gz` (decompress to `rootfs-xiaomi-lmi.img`, flash to `userdata`)
- `SHA256SUMS.txt`

## Flashing & First Boot

> **Safety Warning**: Due to AVB, `boot-xiaomi-lmi.img` **must be flashed to `recovery`**, not `boot`. Never touch `dtbo`, `vbmeta`, `super`, `persist`, or `modem`, and do **not** relock the bootloader.

1. Decompress `rootfs-xiaomi-lmi.img.gz` to get `rootfs-xiaomi-lmi.img`.
2. Boot the phone into Fastboot mode and flash:
   ```bash
   # First install (flashes both recovery and userdata)
   fastboot flash recovery boot-xiaomi-lmi.img
   fastboot flash userdata rootfs-xiaomi-lmi.img
   fastboot reboot recovery
   ```
   **Always flash `boot-xiaomi-lmi.img` (`recovery`) and `rootfs-xiaomi-lmi.img` (`userdata`) together when updating builds** (Build #17 hung at the splash screen when flashing only `userdata` with the old `recovery`).
3. Unlock the screen with default credentials:
   - Username: `user`
   - Password: `147147`
4. Open **Settings → Wi-Fi** after unlocking (the lockscreen cannot select a Wi-Fi SSID).
5. To enable SSH for remote debugging over Wi-Fi:
   ```bash
   sudo rc-update add sshd default
   sudo rc-service sshd start
   ip addr show wlan0
   ```

## Incremental Updates

Once Wi-Fi and SSH are working, regular updates no longer require reflashing `userdata`:

```bash
sudo apk update && sudo apk upgrade
```

## Hardware Support (per `iurd/lmi-postmarketos`)

- **Working**: Display, touch, Wi-Fi, Freedreno/Mesa GPU, `qcom_fg` battery gauge, speaker (TFA9872) / Mic1 (WCD938x) via UCM, `fcitx5` pinyin, `gmobile` rounded corners (`scale = 3`).
- **Not working / Known issues**: Modem (calls/SMS/cellular), camera, fingerprint, GPS, sensors, haptics, BQ2597x fast charging, screen glitches when adjusting brightness, no `adbd` (use Wi-Fi SSH).

## Credits

- [`iurd/lmi-postmarketos`](https://github.com/iurd/lmi-postmarketos)
- [`yuweiyuan8/lmi-nightly-builds`](https://github.com/yuweiyuan8/lmi-nightly-builds)
- [`yuweiyuan8/pmaports`](https://github.com/yuweiyuan8/pmaports)
- [`yuweiyuan8/linux`](https://github.com/yuweiyuan8/linux)
