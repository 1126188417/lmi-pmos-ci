# B19 · postmarketOS + Phosh for xiaomi-lmi

[简体中文](README.zh-CN.md) · [B19 notes, hashes and test steps](B19.md) · [Successful Actions run #21](https://github.com/1126188417/lmi-pmos-ci/actions/runs/51711827268)

Experimental Redmi K30 Pro / POCO F2 Pro build. Offline checks passed. **Hardware untested.** Keep the working #18 pair and a separate personal backup. Writing userdata erases data. The initial test PIN is public (`147147`). Use only a trusted USB host and change it promptly.

- Touch-only Wi-Fi helper with its own buttons and a temporary NetworkManager profile. Supports visible personal PSK networks and selected SAE networks. No credential logging by the helper.
- Squeekboard as the only OSK provider. Fcitx5 remains installed without the device autostart entries.
- Developer USB networking profile, OpenRC startup and USB SSH restrictions. Connectivity and firewall behaviour need device tests.
- No modem changes. Cellular data, calls and SMS remain unsupported.

B19 uses the #18 kernel package cache when its exact key is available. Code pushes on this branch trigger CI. Checks cover ordered source digests, simulated GTK input, mock Wi-Fi and the exported root filesystem. The workflow uploads an expiring artifact and does not publish a release.

## Credits

- [Original #18 tree and notes](https://github.com/1126188417/lmi-pmos-ci/tree/f4c46f2c167b217f80f5ddd41ec197e612104357)
- [iurd/lmi-postmarketos](https://github.com/iurd/lmi-postmarketos)
- [yuweiyuan8/lmi-nightly-builds](https://github.com/yuweiyuan8/lmi-nightly-builds)
- [yuweiyuan8/pmaports](https://github.com/yuweiyuan8/pmaports)
- [yuweiyuan8/linux](https://github.com/yuweiyuan8/linux)
