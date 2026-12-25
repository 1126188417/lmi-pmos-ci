# Redmi K30 Pro / POCO F2 Pro · B19 联网测试版

[中文使用与验证说明](B19.md) · [English](README.md) · [构建 #21](https://github.com/1126188417/lmi-pmos-ci/actions/runs/51711827268)

**当前状态为离线验包通过，真机待测。** 首先保留能启动的 #18 和个人资料备份。写入 userdata 会清空数据。初始 PIN 仍是 #18 的公开测试值 `147147`。只连接可信电脑，尽快修改。

本分支为 xiaomi-lmi 的 postmarketOS + Phosh 添加了独立触摸联网助手、Squeekboard 键盘和 USB 开发者网络配置。默认限制 SSH 来源，不沿用旧版的 Wi-Fi SSH 操作。尚未支持移动数据。

GitHub Actions 在本分支代码更新时自动运行。纯 Markdown 提交不触发构建。工作流使用已缓存的内核包，重新构建设备包和系统，复核 Android 稀疏镜像中的 ext4 根文件系统。下载及校验信息见 [B19.md](B19.md)。

## 来源

- [原有 #18 构建和说明](https://github.com/1126188417/lmi-pmos-ci/tree/f4c46f2c167b217f80f5ddd41ec197e612104357)
- [iurd/lmi-postmarketos](https://github.com/iurd/lmi-postmarketos)
- [yuweiyuan8/lmi-nightly-builds](https://github.com/yuweiyuan8/lmi-nightly-builds)
- [yuweiyuan8/pmaports](https://github.com/yuweiyuan8/pmaports)
- [yuweiyuan8/linux](https://github.com/yuweiyuan8/linux)
