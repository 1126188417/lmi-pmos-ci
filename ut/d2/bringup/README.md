# lmi Ubuntu Touch D2.4 与无线实验

针对已安装本项目 D1 的 lmi。发布配置只生成 boot.img。保留 D2 的 Binder、显示、X11 目录和 USB 模式服务临时调整。相机预览仍会异常退出，USB 文件传输暂不可用。

## 复现

在仓库根目录使用 Node.js 18+，准备 work/old 和 work/new。分别解压 U39e 基准内核组件（Actions artifact 18063362591）和本分支 D2 内核组件（run 52494530838，artifact 18134613864）。D1 镜像取自 run 52450484822 的安装包。脚本核对输入 boot 的 SHA256、内核配置、模块版本、设备树和镜像大小。

```sh
mkdir -p work
cp ut/d2/bringup/{pack.js,d2-fix,d2-diag} work/
node work/pack.js /path/to/D1/boot.img release
sha256sum work/d2-boot.img
```

历史构建产物有保留期限。若产物过期需要使用本地存档。发布版 SHA256 为 7315777d8a44016071955c182cb636fd658641b4c00e2805d08b48359aea800e。临时启动用 fastboot boot work/d2-boot.img。仅限已有 D1 的手机。

## 真机验证

- 启动后向 /dev/wlan 发送 ON，NetworkManager 可扫描和连接 Wi-Fi。
- 部分启动收到 DHCP 租约后缺少直连和默认路由。lmi-route 从本次租约提取子网和网关，仅在 Wi-Fi 缺省路由缺失时补路由。
- 系统可能退至 1970 年，导致 TLS 证书时间错误。lmi-clock 在网络就绪后重新触发校时。保留 TLS 证书检查。
- D2V24 诊断镜像在首次连接和 Wi-Fi 关闭再开启后均恢复路由并完成 NTP 同步。phablet 用户对 open-store.io、api.open-meteo.com、www.baidu.com 的 IPv4 HTTPS HEAD 均返回 200，www.ubuntu.com 返回 301。发布版移除了诊断服务。永久启动待验证。

## 临时测试

test 模式自动断开并重新开启 Wi-Fi，向少量公共网站发送 HTTPS HEAD，并通过 USB 只读内存盘提供测试日志。仅在自己的测试机和网络上执行，日志可能含内网地址及设备信息，请勿公开原始日志。实验前复制下面指定的文件再运行 node work/pack.js /path/to/D1/boot.img test，生成 work/d2.img。临时测试通过 fastboot boot work/d2.img 运行。

- 默认 d2-diag 为 D2V24 断线重连测试。
- SIM 实验把 experiments/sim-hook.sh 追加至 work/d2-fix，并用 experiments/sim.sh 覆盖 work/d2-diag。该配置按测试记录重建。Android radio HAL 注册两个 slot，oFono 仍未列出 modem。移动数据待修复。
- 热点实验保留原版 d2-fix，用 experiments/ap.sh 覆盖 work/d2-diag。通过 NetworkManager 在空闲接口建立内存连接，临时随机密码在手机 /run/lmi-ap-key。仅在受控网络使用。D2V30 观察到 STA+AP 能力声明，当时上游断开，未执行 AP 激活。D2V31 延长等待，未经实机验证。需用独立扫描设备核验实际 BSSID、重启持久性和转发。
