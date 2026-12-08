## PaperPlay v1.0.21

- Linux 恢复透明窗口与统一底部播放栏透明度；切换效果不再隐藏窗口。
- GNOME / Wayland 提供「亚克力（桌面扩展）」入口：需安装适配当前 GNOME 的 Blur my Shell，在 Applications 中为 PaperPlay（io.github.qianyuan1437.paperplay）启用应用模糊。未配置时为透明回退，不保证仅安装应用即可获得桌面模糊。
- 统一 Linux 标题栏，补齐八方向缩放边缘与更紧凑的初始尺寸。
- 媒体列表边缘改为真正的透明度渐变，适配透明窗口。
- 视频画面和底部播放栏统一显示音量百分比；滑块、键盘、滚轮以 5% 档位调节。
- 修复 Linux 暂停状态下从纯音频恢复视频时，视频轨道偶发未输出画面的问题。
- Windows 与 Ubuntu 24.04 amd64 同步构建，提供安装包、压缩包与 SHA256 校验。
