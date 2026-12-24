# lmi-pmos-ci

[English](README.md) | 简体中文

**Redmi K30 Pro / POCO F2 Pro (`xiaomi-lmi`, SM8250)** 运行 **postmarketOS + Phosh** 的 GitHub Actions 自动构建仓库。

## 当前状态

- **Build #14** (`7b63b3d`)：首次完整构建成功（`1h 41m 29s`）—— 设备可正常启动至 Phosh 桌面，并保存了 `pmb-lmi-v3` 缓存（约 322 MB）。由于 `--no-recommends`，初始屏幕键盘在底部显示错位/挤压。
- **Build #17** (`df1fd1a`)：快速构建验证成功（`7m 24s`，命中缓存）—— 新增 `stevia` OSK、`font-cantarell`、`font-dejavu`、`font-noto-cjk` 与 `openssh`；修复了缓存恢复 key 与目录权限。`boot-xiaomi-lmi.img` 与 `rootfs-xiaomi-lmi.img` 成对刷入后可正常进入 Phosh，但屏幕键盘未出现。
- **Build #18** (`75283a3`)：快速构建验证成功（`7m 23s`，命中缓存，产物 `xiaomi-lmi-pmos-phosh-18`，`1.12 GB`）—— `device-xiaomi-lmi` 升级至 `pkgrel=13`，移除 `fcitx5.desktop` 自启，并默认启用 OpenRC `sshd` 自启。设备可正常启动至 Phosh，**当前卡点**：`stevia` 屏幕键盘仍未弹出（即使开启无障碍 → 屏幕键盘，右下角仍无小键盘图标）。
- **下一步**：通过 USB SSH（`ssh user@172.16.42.1`，密码 `147147`）连机排查 `/usr/share/applications/sm.puri.OSK0.desktop`、运行进程与 `stevia`/`phosh-osk-data-en` 包状态，无需再整包重刷。

## 仓库内容

- 上游基础：
  - [`yuweiyuan8/pmaports`](https://github.com/yuweiyuan8/pmaports)（分支 `nikroks/alioth`）
  - [`yuweiyuan8/linux`](https://github.com/yuweiyuan8/linux)（分支 `v6.19`，`6.19.0-rc8-sm8250`）
- [`iurd/lmi-postmarketos`](https://github.com/iurd/lmi-postmarketos) 覆盖包：
  - `linux-postmarketos-qcom-sm8250-lmi`（`pkgrel=3`：`qcom_fg` 电量计 + 声卡 `"lmi"` 重命名）
  - `device-xiaomi-lmi`（`pkgrel=13`：中文界面、`fcitx5` 拼音输入法且已禁用 `fcitx5.desktop` 自启、`gmobile` 圆角适配、3× Phoc 缩放、ALSA UCM 扬声器/麦克风、nftables DHCP/mDNS，并默认启用 OpenRC `sshd` 自启）
- 额外 rootfs 包（`--add`）：`eudev`、`stevia`、`font-cantarell`、`font-dejavu`、`font-noto-cjk`、`openssh`
- 工作流模式切换（`build_mode`）：
  - `full`：从头构建内核、固件与设备包，并更新 GitHub Actions 缓存（`pmb-lmi-v3`）。
  - `fast`：复用缓存的包、签名密钥与 ccache，快速重建并导出 rootfs（约 7 分钟）。

## 构建产物

每次成功运行工作流都会上传产物（`xiaomi-lmi-pmos-phosh-<run>`），包含：

- `boot-xiaomi-lmi.img`（已验证 `< 128 MiB`，刷入 `recovery` 分区）
- `rootfs-xiaomi-lmi.img.gz`（解压得到 `rootfs-xiaomi-lmi.img`，刷入 `userdata` 分区）
- `SHA256SUMS.txt`

## 刷入与首次启动

> **安全警告**：由于 AVB 限制，`boot-xiaomi-lmi.img` **必须刷入 `recovery` 分区**，切勿刷入 `boot`。切勿触碰 `dtbo`、`vbmeta`、`super`、`persist`、`modem`，也**不要**重新上锁 Bootloader。

1. 解压 `rootfs-xiaomi-lmi.img.gz` 得到 `rootfs-xiaomi-lmi.img`。
2. 手机进入 Fastboot 模式并刷入：
   ```bash
   # 刷入 recovery 和 userdata
   fastboot flash recovery boot-xiaomi-lmi.img
   fastboot flash userdata rootfs-xiaomi-lmi.img
   fastboot reboot recovery
   ```
   **每次更新构建建议将 `boot-xiaomi-lmi.img`（`recovery`）和 `rootfs-xiaomi-lmi.img`（`userdata`）成对一起刷入**（Build #17 实测仅刷 `userdata` 保留旧 `recovery` 会卡第一屏）。
3. 使用默认凭据解锁屏幕：
   - 用户名：`user`
   - 密码：`147147`
4. 解锁后打开 **设置 → Wi-Fi**（锁屏界面无法选择 Wi-Fi SSID）。
5. 如需通过 Wi-Fi 开启 SSH 远程调试（`sshd` 已默认启用自启）：
   ```bash
   ip addr show wlan0
   ```

## 增量更新

Wi-Fi 与 SSH 正常工作后，日常更新无需再整包重刷 `userdata`。
