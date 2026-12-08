# PaperPlay

Windows / Ubuntu 24.04 上的 **Wallpaper Engine 视频订阅管理器与本地影音播放器**。基于 Flutter，界面沿用 [OpenSpeak](https://github.com/QianYuan1437/OpenSpeak) 的圆角卡片与主题系统。

[下载 Windows / Ubuntu 版](https://github.com/QianYuan1437/PaperPlay/releases/latest) · [官方网站](https://QianYuan1437.github.io/PaperPlay/) · [全部 Release](https://github.com/QianYuan1437/PaperPlay/releases)

## 功能

- **订阅管理**：自动读取 Steam 注册表和 `libraryfolders.vdf`，发现多个库中的 `steamapps/workshop/content/431960`；读取 `project.json` 视频项目、预览、标题和标签。缓存浏览、搜索、收藏、排序、批量操作。
- **播放队列**：视频或纯音频模式；顺序播放（末尾停止）、随机播放（避免连续重复）、单曲循环、列表循环；拖动排序、上一首/下一首、保存/重命名/更新/删除播放列表。
- **视频播放**：使用 media_kit / libmpv，支持播放暂停、进度、音量、全屏。纯音频界面可选快速切换或节省资源；后台停止解码设置优先生效。托盘支持恢复窗口、暂停、切歌和退出。
- **本地媒体**：导入文件或递归导入文件夹，支持 MP4、MKV、WebM、MOV、AVI 等视频和 MP3、FLAC、WAV、M4A、OGG 等音频，共享收藏与播放列表。
- **统一外观**：八种主题色、浅色/深色/跟随系统；卡片、菜单、下拉项与对话框统一圆角。
- **预览隐私**：标题栏、设置和媒体列表中的「模糊预览」同步，覆盖所有封面与视频画面，控件保持清晰并持久保存；不会改变原始媒体文件。
- **紧凑布局**：默认 1040×700，按屏幕工作区域和 DPI 自动收缩；等高概览卡片、双栏设置，窄窗口自动适配。
- **性能面板**：CPU、GPU、工作集内存、进程 I/O 平滑曲线；启用性能统计后从应用启动开始持续采样，切换页面和收起窗口不中断，设置与性能页可同步开关，支持 1 / 2 / 5 秒间隔，最多保留 60 个采样点。GPU 使用 Windows PDH 计数器，只统计当前进程最繁忙的 GPU 引擎；后台线程采样，驱动不支持或读数不可用时显示「—」并保留曲线缺口。CPU 按整机逻辑处理器总算力归一化，I/O 是进程读写字节速率（不等同于磁盘占用率）。
- **后台优化**：默认最小化/收起后停止视频解码、音频继续，恢复窗口时恢复视频；主动选择的纯音频模式保持不变。可配置闲置封面缓存释放与 32 / 64 / 128 MB 缓存上限（不包含仍在显示的图像与播放器内存）。
- **窗口材质**：纯色、透明、亚克力、云母，背景不透明度与减少动效；性能页与设置共用配置。亚克力需要 Windows 10 1803+，云母需要 Windows 11，旧系统自动回退纯色。系统透明效果/节能策略可能影响材质呈现。
- **检查更新**：设置中手动检查 GitHub 最新正式 Release；点击侧栏版本号可直接跳转并检查，发现更新后打开发布页下载；匿名 API 限流时自动使用官方 Release 页面作为备用检查路径。
- **统一图标**：浅黄色背景、透明外缘、双齿轮轮廓与放大播放符号。应用内、任务栏与托盘图标按播放引擎状态显示三角 / 暂停；桌面快捷方式使用静态品牌图标。

## v1.0.19

修复纯音频播放时从托盘或任务栏恢复窗口造成音频和进度条停顿：后台已经停止的视频解码器保持关闭，显示窗口只恢复界面，明确切换到视频模式才重新开启解码。普通视频模式仍在恢复窗口时自动恢复画面；前台快速切换、节省资源、暂停状态和后台优化设置继续生效。

新增真实托盘点击与任务栏恢复回归，检查播放时钟连续性、暂停保持、重复恢复事件和后续视频播放。使用 4K 长关键帧间隔媒体复现并验证修复。

补充视频纹理同步：新帧不仅要完成渲染，还必须属于 Flutter 当前绑定的纹理，才解除切换遮罩。新增延迟纹理绑定测试，覆盖分辨率变化时的异步通知时序。

## v1.0.17

切换视频或从纯音频恢复时，等待第一帧真正渲染完成再显示画面；同分辨率复用纹理也不会残留旧视频。原生帧同步只读取轻量状态，不复制视频图像、不增加整文件缓存。取消恢复画面时额外的封面淡出等待。

设置和性能页共用「音频模式：快速切换 / 节省资源」。默认快速切换在音频界面保留视频解码，避免重新启用视频轨道导致播放时钟停顿；代价是前台资源占用较高。节省资源模式关闭视频解码，切回时需要重新解码，但不会显示陈旧画面。后台停止视频解码开关始终优先，纯音频界面允许显示器休眠。选择、暂停状态和播放进度均持久保存。

新增真实纹理像素测试，覆盖同分辨率切换、分辨率改变，以及两种策略下播放/暂停时的音频恢复；复测约 500 MB / 1.5 GB 文件的连续续播与独立进程重启。

## v1.0.16

修复前后切换视频时，视频区域短暂闪出启动封面或纯音频背景的问题：解码器重置期间不再依据空的视频尺寸判断为音频文件，切歌保留原视频显示组件。纯音频切回视频时仍等待视频尺寸就绪后淡出封面。

核查记忆播放进度：使用约 500 MB 和 1.5 GB 的 1080p H.264 测试文件，验证硬盘直读、128 MB 内存缓存下的连续前后切换、暂停/播放中的音频模式切换及独立进程重启续播。恢复继续使用原生起播位置，不整段载入文件或通过播放后反复跳转恢复。新增画面覆盖层和跨进程续播回归，随 Windows CI 与 Release 构建执行。

## v1.0.14

订阅库默认按「最近修改」排序，可在设置中选择并保存；新增「记忆播放进度」，按文件记录视频与音频的位置，切歌或重启后续播，播放完毕从头开始，关闭选项清除记录。

本地媒体合并文件/文件夹导入菜单，文件夹在设置的「媒体来源」中添加与移除，移除只影响媒体库记录；单独导入或其他保留目录引用的文件继续保留。已有媒体与目录在启动时按需补充封面，MP4/M4A 内嵌音频封面默认展示并跟随全局模糊预览。读取复用 [audio_metadata_reader](https://github.com/ClementBeal/audio_metadata_reader)，在后台跳过媒体数据段、缓存封面，不读取完整视频到内存。

本地媒体移除重复的「只听声音」入口，播放遵循全局纯音频开关；滚动条与卡片保持间隔，限制在播放栏上方。检查更新并入「关于 PaperPlay」，侧栏版本按钮仍可直达检查。

## v1.0.13

设置 → 窗口与后台播放新增「隐私模式」，开启后托盘悬浮提示只显示 PaperPlay 与播放状态，不显示媒体名称；切换媒体、暂停、最小化和重启后持续生效。任务栏窗口标题保持 PaperPlay。关闭开关恢复当前媒体名称。

## v1.0.12

修复视频图窗内拖动超过自动隐藏时间后无法跳转的问题：按住或拖动时保持控件可见，松手后才提交一次跳转，支持暂停、播放与全屏。进度条改为图窗内整行显示，扩大鼠标命中区域。播放器视频模式隐藏下方重复进度条；纯音频模式与其他页面保留底栏进度控制。

## v1.0.11

修复 Windows 视频纹理替换的线程竞争；画面内与底部进度条统一在松手后跳转，连续请求合并，旧视频的拖动不会作用到下一条视频。音频切换保留显示组件，精确跳转跳过中间帧的渲染，切歌不再先重建即将关闭的视频解码器。

设置与性能页新增「视频加载方式」：硬盘直读采用小缓冲；内存缓存采用 libmpv 异步分段预读，可选 128 / 256 / 512 MB，前向与后向缓存共享该容量预算。针对 500–1500 MB 文件，不整段读入 Dart 内存、不复制到临时硬盘缓存。容量为解复用数据包预算，解码帧、GPU 纹理与界面仍有额外内存开销。底部播放条与全局透明、亚克力、云母共用背景。

## v1.0.10

修复媒体正常播放时播放条残留 `Could not open codec` 的误报：解码诊断先验证播放进度与视频输出，恢复后清除；真正的无视频输出、无音频解码或文件损坏仍显示错误。清空队列、切换文件取消旧诊断；跳过丢失文件后不会污染下一条正常视频。正常播放完成后照常前进，不会被非致命驱动诊断阻断。

官网改为分栏交互体验，提供自带视频播放、纯音频视图、收藏搜索、队列管理、本地文件导入、主题/模糊/动效设置。浏览器性能页显示真实浏览器帧率与帧间隔，不冒充桌面 CPU/GPU 数据。支持窄屏、键盘与减少动效，Pages 部署前自动运行浏览器回归与无障碍检查。

## v1.0.9

新增进程 GPU 占用曲线，与 CPU、内存、I/O 共用统计开关和采样历史；原生计数器在后台线程读取，不阻塞界面或窗口退出。统计卡片删除小字说明，只保留名称、当前值和曲线，窄窗口自动排为两列。

## v1.0.8

音频切回视频时保留显示组件，在视频输出准备好后平滑显示，模式开关立即响应。纯音频开关移至全局顶栏；底栏封面和标题均可打开播放器，标题单行居中对齐，超长标题自动滚动，减少动效或收起窗口时停止滚动。

性能统计由应用统一管理，默认启用，可在设置或性能页关闭并记住选择；启用后从启动开始连续采样，切换页面不清空曲线。移除采样说明行和后台优化悬浮提示。

## v1.0.7

托盘退出先移除可见界面，保留数据落盘并限制播放器清理等待。队列操作合并到一行，刷新按钮移入订阅卡片，文字操作统一圆角描边按钮。

新增性能页与概览入口，展示真实进程资源曲线；支持后台停止视频解码、预览缓存与采样频率设置。窗口材质参考 SaltUI 的视觉风格，复用 flutter_acrylic 实现透明、亚克力与云母，所有选项持久保存并与设置同步。

## v1.0.6

修复恢复队列后先点击视频区域播放按钮导致黑屏的问题；首次播放统一经过文件载入，加载期间防止重复点击。设置行增加留白和高度，圆角悬停区域完整覆盖文字。

## v1.0.5

设置卡片同行等高，关于卡片仅保留操作入口；纯音频开关与播放栏双向同步。概览视频恢复 16:9，媒体库上下滚动边缘采用柔和渐变。

## v1.0.4

移除页面大标题和说明文案，播放器标题与音频/托盘控制置于顶部同一行。概览视频铺满可用区域；媒体库搜索栏上移，滚动条独立留白，模糊按钮更紧凑。

## v1.0.3

程序和开始菜单/桌面快捷方式统一使用稳定的 Windows 应用标识，固定图标来自 EXE 内嵌资源；覆盖升级保留原安装目录和快捷方式路径。启动资源使用 EXE 所在目录的绝对路径。

推荐直接运行新版安装包进行覆盖升级。若之前已卸载或移动便携版目录，旧固定项可能仍指向已删除的入口：安装后如仍显示白色图标，请取消固定旧项，再从「开始 → 所有应用 → PaperPlay」重新固定一次。程序不会修改 Windows 开始菜单的内部固定项数据库。

`tool/test_shell_identity.ps1` 验证原生标识、启动路径及图标资源；`tool/test_installer_upgrade.ps1` 仅允许在临时 GitHub Actions 环境执行旧版升级/重装测试，不会在本机安装软件。

## v1.0.2

修复纯音频播放期间模糊开关的渲染闪烁，统一所有模糊开关。进度拖动改为本地预览、松手后单次跳转，避免旧播放位置拉回滑块；进度条独立重绘，收藏等无关操作复用现有主题。

原生回归测试逐帧比较静止按钮的像素，覆盖实际音频播放；组件测试验证拖动跳转、失效跳转恢复和周边页面重绘隔离。调试测试可设置 `PAPERPLAY_TEST_INSTANCE=1`，使用独立互斥锁与临时媒体库，与已运行的正式版共存；正式版仍保持单实例。

## 使用

1. 下载安装版 EXE，或把便携 ZIP **完整解压**，运行 `paperplay.exe`。请保留全部 DLL 与 `data` 文件夹。
2. 启动后自动扫描 Steam。无结果时，在设置中添加 Steam 根目录、库目录或 `431960` 文件夹，然后扫描。
3. 在订阅库选择媒体，播放或加入队列。队列可拖动排序，并保存为命名列表；要编辑已存列表，加载后调整队列，再选择「用当前队列更新」。
4. 点击「只听声音」切到音频界面；设置/性能中的音频模式可选快速切换或关闭视频解码以节省资源。标题栏「收起到托盘」隐藏窗口并继续播放，默认后台停止视频解码。默认关闭窗口也收起到托盘，从托盘菜单退出。

扫描仅包含本机已下载且 `type=video` 的项目。scene、web、application 不作为视频播放，不解包 `scene.pkg`。Steam 负责下载与订阅更新；本应用不查询在线订阅状态。缓存可能包含已取消订阅或暂时离线的项目，播放时自动跳过缺失文件，也可手动移出记录。移出记录**不删除磁盘文件、不取消订阅**，再次扫描会重新发现仍在磁盘中的项目。

无音轨的视频在后台优化或纯音频模式下原位暂停，回到视频模式或恢复窗口后续播；手动暂停的项目保持暂停。播放支持程度取决于文件编码与随包的 libmpv 解码能力。

## 构建与验证

需要 Flutter **3.41.7**、Visual Studio C++ 桌面开发工具及 Windows SDK；安装包需要 Inno Setup 6。

```powershell
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter test integration_test/playback_test.dart -d windows --dart-define="TEST_MEDIA=$((Get-Location).Path)/test/fixtures/sample.mp4"
flutter test integration_test/interaction_test.dart -d windows --dart-define="TEST_MEDIA=$((Get-Location).Path)/test/fixtures/sample.mp4"
flutter test integration_test/video_switch_surface_test.dart -d windows
flutter test integration_test/video_transition_test.dart -d windows
flutter test integration_test/large_resume_test.dart -d windows
flutter build windows --release
./tool/package.ps1 -Version 1.0.21
```

保留 `windows/` 与 `linux/` 桌面平台；Pages 是独立静态介绍站，不是 Flutter Web。测试视频由 FFmpeg 的 `testsrc2` 与 `sine` 合成，不包含用户订阅内容。

大文件续播测试默认使用短视频。可用 `tool/make_large_media_fixture.ps1` 生成约 500 MB / 1.5 GB 文件，再通过 `RESUME_A`、`RESUME_B` 的 `--dart-define` 指定路径；`RESUME_ROUNDS` 控制往返次数。指定相同的 `RESUME_STORE`，分别以 `RESUME_PHASE=seed` 和 `RESUME_PHASE=restore` 启动两次测试，即可校验跨进程恢复。测试使用独立媒体库，不修改个人配置。

`Windows CI` 检查格式、静态分析、单元/组件测试、原生播放器/托盘集成测试并编译 Windows。`Windows and Ubuntu Release` 可在 Actions 手动输入 `X.Y.Z` 触发，或推送 `vX.Y.Z` 标签；每次发布新版本，保留历史 Release，不覆盖既有发布。

Release 包含 Windows 便携 ZIP、Inno Setup 安装包、Ubuntu DEB / tar.gz、SHA-256 校验、构建信息以及 GitHub 自动提供的源代码归档。ZIP 包含完整 Flutter Release 目录、原生播放库和许可证。仓库首次部署 Pages 时设置 **Settings → Pages → Source: GitHub Actions**。

## 数据与代码

设置、媒体缓存、收藏、列表及队列保存在系统应用支持目录中的 `library.json`，可从设置「打开数据目录」访问。写入串行化，保留 `.bak`；损坏时尝试恢复备份。启动恢复队列但不会自动播放。每个用户只运行一个实例，避免多进程写入冲突。

| 目录 | 内容 |
| --- | --- |
| `lib/services/steam_scanner.dart` | Steam 发现、VDF 解析、隔离任务扫描、文件路径校验 |
| `lib/services/playback_controller.dart` | 原生播放、队列与音视频切换 |
| `lib/services/library_store.dart` | 持久化与备份恢复 |
| `lib/ui/` | 概览、媒体库、队列、播放器、设置、共享主题 |
| `test/`、`integration_test/` | 扫描与数据测试、原生播放和窗口测试 |
| `docs/` | GitHub Pages |
| `tool/package.ps1` | 完整 Windows 发布打包 |

## 参考与许可

应用原创代码采用 MIT；复用的 OpenSpeak 主题保留 MIT 署名。Dart 插件与原生二进制各自适用其许可证，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 和发行包 `licenses/`。播放器直接复用成熟组件，没有复制其他项目的媒体内容。

- [OpenSpeak](https://github.com/QianYuan1437/OpenSpeak)：主题实现与视觉风格。
- [media_kit](https://github.com/media-kit/media-kit)：Flutter 视频/音频播放。
- [window_manager](https://github.com/leanflutter/window_manager)、[tray_manager](https://github.com/leanflutter/tray_manager)：桌面窗口与系统托盘。
- [Steam Deck Wallpaper bridge](https://github.com/DavisSolomon/Stream-Deck-Wallpaper-Engine)：参考其文档中的 Steam Workshop 目录约定；扫描实现为本项目原创。

PaperPlay 与 Valve / Wallpaper Engine 无隶属关系，不分发用户媒体。

## Ubuntu 24.04 amd64

使用 `sudo apt install ./PaperPlay-1.0.21-ubuntu-24.04-amd64.deb` 安装。tar.gz 用户需安装 libmpv2、libgtk-3-0t64、libayatana-appindicator3-1、libkeybinder-3.0-0、xdg-desktop-portal 及桌面对应的 portal 后端。支持原生 Steam、Flatpak、Snap 本地订阅目录与手动添加目录。

Linux 支持纯色及透明窗口，含统一标题栏、八方向缩放和列表边缘透明渐变。GNOME / Wayland 的桌面背景模糊需要 [Blur my Shell](https://extensions.gnome.org/extension/3193/blur-my-shell/)：安装与当前 GNOME 版本匹配的扩展，在扩展的 Applications 中启用应用模糊，并把 PaperPlay（`io.github.qianyuan1437.paperplay`）加入名单；应用内选择「亚克力（桌面扩展）」并调整背景不透明度。未配置扩展时只提供透明，不会假装已启用桌面模糊。性能统计提供 CPU、内存和 I/O，GPU 暂显示「—」。GNOME 托盘需要 Ubuntu AppIndicators 扩展。X11 路径由 CI 验证，Wayland 仍需实机验证。

Ubuntu 工作流支持 main、PR 和手动触发；正式 Release 同时包含 Windows 和 Ubuntu 的安装包、压缩包及校验文件。
