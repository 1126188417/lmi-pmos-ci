# D1 对应的 B19 恢复包

本目录含已记录通过的 B19 构建 #21 成对 boot / userdata 镜像。userdata 从该构建的原始镜像转换成 Android sparse 格式，恢复时不需要在电脑解压出巨大的 raw 文件。

本包恢复 B19 系统，不能恢复个人数据。执行会再次清空整块 userdata。恢复后使用 B19 的 user / 初始 PIN 147147，尽快修改密码。

1. 将此包解压到独立目录，例如 C:\lmi-B19-recovery，不能与 Ubuntu Touch 安装包混放。
2. 放入先前使用的 fastboot.exe，或保留用户目录下的 fastboot.exe。
3. 按住电源与音量减，出现 FASTBOOT 后松开按键，连接 USB。
4. 执行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\lmi-B19-recovery\Restore-B19.ps1 -EraseUserdata
```

脚本只擦除/写入 userdata 并写入 boot，然后重启。保持 Bootloader 解锁。不要刷 super、固件或锁定 Bootloader。若无法进入 FASTBOOT，请停止写入；此恢复包不能处理 Bootloader/硬件故障。

原始 B19 运行：https://github.com/1126188417/lmi-pmos-ci/actions/runs/51711827268
boot SHA256：dbcfab338b67008d95b8475cc3d6e65682b3a4a4b689c005e4507badde3fd990
原始压缩 rootfs SHA256：9cc52981c34e8661c9053b0638482bafb94fb2d0433a99e3d8345915b6ade399
