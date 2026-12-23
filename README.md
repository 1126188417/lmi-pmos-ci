# lmi-pmos-ci

GitHub Actions automated build repository for **Redmi K30 Pro / POCO F2 Pro (`xiaomi-lmi`)** running **postmarketOS + Phosh**.

## What's included
- Upstream `yuweiyuan8/pmaports` (`nikroks/alioth`) + `yuweiyuan8/linux` (`v6.19`)
- `iurd/lmi-postmarketos` overlays:
  - `linux-postmarketos-qcom-sm8250-lmi` (`pkgrel=3`: `qcom_fg` battery gauge + sound card `"lmi"` rename)
  - `device-xiaomi-lmi` (`pkgrel=12`: Chinese UI, `fcitx5` pinyin, `gmobile` rounded corners, 3x Phoc scale, ALSA UCM speaker/mic, `nftables` DHCP/mDNS)
- Fast/full build toggle (`build_mode`: `full` vs `fast`) with GitHub Actions cache for compiled packages & ccache.

## Outputs
- `boot-xiaomi-lmi.img` (verified `< 128 MiB`, flash to `recovery` partition per `iurd/lmi-postmarketos`)
- `rootfs-xiaomi-lmi.img.gz` (decompress and flash to `userdata` partition)
- `SHA256SUMS.txt`
