# Ubuntu Touch lmi D1 安装包

适用：已解锁 Bootloader、128 GB Redmi K30 Pro / POCO F2 Pro（lmi），此前已通过 U7 屏幕及 vendor 检查的这台设备。

本包是首次完整安装验证版，目标是进入并操作 Lomiri。镜像构建和文件系统检查通过不代表已在手机验证桌面、触摸、Wi-Fi、通话或相机。不提供官方 OTA，不建议作为唯一日用系统。

## 数据影响

刷入脚本先执行 `erase userdata`，再写入 userdata 和 boot。手机 userdata 内的 B19、个人文件、应用和设置、U4 测试文件全部丢失。8 GiB 初始文件系统会由 Halium 在首次启动时扩展到 userdata 容量。该操作不是安全擦除。

脚本不写 super、vendor、odm、dtbo、recovery、vbmeta、persist 或基带分区；现有 Android 16 / SDK 36 vendor 配套沿用 U7 已检查的版本。其他 vendor 版本不可直接套用。

## 刷入

1. 先在电脑保存个人资料，下载并解压同次构建的 `lmi-B19-recovery-for-D1` 恢复包。它恢复 B19 系统，不能恢复你的个人资料。
2. 将本安装包完整解压到单独目录，例如 `C:\lmi-D1`。使用原先能运行 U7 的 `fastboot.exe`，放在本目录或 `C:\Users\你的用户名\` 下。不要把安装包和恢复包解压到同一个目录。
3. 手机关机，按住电源和音量减进入 FASTBOOT，连接 USB；只连接这一台 Android 手机。
4. 在 PowerShell 执行（路径按实际修改）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\lmi-D1\Flash-LMI.ps1 -EraseUserdata
```

脚本校验包内 SHA256、机型、解锁状态、bootloader 模式和 userdata 容量后刷入。若检查失败，按报错处理，不要删掉检查直接刷。不要求重新解锁，也不要重新锁定 Bootloader。

5. 自动重启后，首次启动等最多 10 分钟。进入向导/桌面后验证：能否解锁、从左侧呼出启动栏、打开系统设置、点击和滑动、输入文字。

本地用户为 `phablet`，初始调试 PIN 为 `147147`；进入系统后立即在设置里更改。保留标准 USB/ADB 功能，不新增开放的网络登录服务。USB ADB 是否能使用仍需真机验证。

## 黑屏或启动失败

不要重复清数据或反复刷入同一包。等满首次启动时间后，按住电源和音量减回到 FASTBOOT，使用独立恢复包中的 `Restore-B19.ps1 -EraseUserdata`。只有系统启动失败通常不影响 Bootloader；若无法进入 FASTBOOT，本包不能保证恢复，请停止继续写入。

若已有可用且已授权的 ADB，可将 `adb shell journalctl -b -u lxc-android-config -u lightdm --no-pager` 和用户会话日志保存到电脑用于定位。不要公开包含个人信息的完整日志。

## 组成

复用已能在这台手机启动的 lmi Android 16 内核和 DTB，采用标准 Halium dynparts initrd；Ubuntu Touch Noble ARM64 根文件系统和完整 Halium 16 通用适配文件，持久化安装于 userdata 内的 ubuntu.img。使用系统默认的 systemd、LXC Android 和桌面服务，不采用 U7/U8 的 RAM 临时容器、三色测试及定时重启。
