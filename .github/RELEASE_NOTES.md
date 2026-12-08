## PaperPlay v1.0.20

- 新增 Ubuntu 24.04 amd64 桌面版本，包含视频订阅库、本地媒体、播放队列、纯音频、续播和托盘操作。
- 支持原生 Steam、Flatpak 和 Snap 的本地库路径，Linux 文件名保持大小写区分。
- 移植新帧同步与音频后台恢复策略；Linux 性能面板提供 CPU、内存和 I/O，GPU 不可读时显示「—」。
- Linux 使用纯色窗口，亚克力、云母及 Windows 专用效果不提供。
- Windows 新帧遮罩等待 Flutter 接收当前纹理后才解除，避免异步纹理切换时残留旧画面。
- GitHub Actions 在 Ubuntu 24.04 构建并测试，提供 .deb、tar.gz、构建信息和 SHA256；Windows 安装包继续同步提供。

Ubuntu 安装：`sudo apt install ./PaperPlay-1.0.20-ubuntu-24.04-amd64.deb`。
便携压缩包仍需系统安装 libmpv2、libgtk-3-0t64、libayatana-appindicator3-1、libkeybinder-3.0-0、xdg-desktop-portal 及桌面对应的 portal 后端。
GNOME 托盘需要启用 Ubuntu AppIndicators 扩展。X11 路径由 CI 验证；Wayland 桌面仍需实机验证。
