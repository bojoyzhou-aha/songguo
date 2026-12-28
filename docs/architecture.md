# 松果工程设计 · 方案 C

目标平台为索尼 Android TV、Android 手机、iPhone、macOS。电视和手机共用 Android 宿主。优先保证硬解、画面和音频正确，再评估共享代码能减少多少维护工作。默认播放后端待真机选型。

## 当前代码与扩展位置

| 目录 | 职责 | 本次状态 |
|---|---|---|
| `lib/main.dart`、`lib/src/catalog.dart` | Flutter 初始化、搜索输入、结果和焦点交互 | 手机与宽屏共用一页，示例作品只有剧照 |
| `crates/songguo-core` | Rust 领域逻辑，后续供家庭服务复用 | 无网络依赖，按片名、类型、题材交集筛选，返回稳定 ID |
| `rust/src/api.rs`、`hook/build.dart` | flutter_rust_bridge 接口和 Native Assets 编译 | 异步传输检索条件与结果，Rust 和 Dart 均锁定 2.13.0 |
| `lib/src/rust/`、`rust/src/frb_generated.rs` | 自动生成的桥接代码 | 随源码分发，接口变更后运行 `make bridge` |
| `lib/src/playback/samples.dart` | 枚举包内短片、系统选片，注入候选播放页 | `PlaybackSource` 标识包内资源或单次授权的视频，取消选片不启动引擎 |
| `lib/src/playback/mpv_probe.dart` | media_kit 调用 libmpv，播放进度、解码属性、异常和释放 | 第一个候选，Android 优先使用 MediaCodec Surface 输出，解码器启动或输出失败时最多回退一次 |
| `android/`、`ios/`、`macos/` | 宿主入口、设备适配和构建 | Android 含 Leanback 入口，Apple 待在 Mac 验证 |
| `assets/sg3/` | 设计参数、图集和图标 | 仅包含客户端及自动化测试需要的素材 |
| `tools/`、`test/` | 构建环境、自动化验收和指标计算 | 运行方式见根目录 README |

## 播放路径

1. 使用 `media_kit` 驱动 libmpv，先验证本地短片。`SamplesPage.open` 允许将同一个资源交给另一播放页。SG-04 新增 `vlc_probe.dart`，用 Android LibVLC 和 Apple VLCKit 对比。Media3、AVPlayer 只用于原生基准。每次运行只启动一个引擎。
2. 在两种候选都跑过后，按共同能力定义播放接口。输入包括资源句柄、版本、起始时间和轨道偏好。输出包括首帧、实际解码器、轨道、进度、缓冲、掉帧、失败和退出。平台相关诊断可缺失，必须保留“未知”。SDK 入口按版本打包，Android 与 Apple 仍各自编译。
3. 视频数据留在播放引擎和平台图形栈。Flutter 绘制控件，Rust 负责规则与会话。首版要测 Flutter 纹理合成对 HDR、帧时序和功耗的影响。若需要原生 Surface 或平台图层，在输出适配处实现。
4. 以经验证的设备、系统版本、编码及输出链路为粒度记录兼容例外。两种候选都无法满足某项原生能力时，再评估局部原生后端。首版避免同时维护多个生产播放栈。

## 选片与 Android 输出

- `songguo/document` 只选择单个视频。Android 通过 `ACTION_OPEN_DOCUMENT` 取得只读描述符，传给 libmpv 的是 `fd://`，软件重试前将描述符定位到开头。iOS 使用 UIDocumentPicker，macOS 使用 NSOpenPanel 和用户选择文件的只读沙箱权限。播放页退出动画结束、播放器停止后释放描述符或安全作用域。当前不保存目录授权，不建立持久索引。
- Android 默认用 `mediacodec_embed`。设备解码器无法打开、输出缓冲区读取失败或视频输出链初始化失败时，先销毁原播放器，再用 `hwdec=no` 和 libmpv 软件渲染接口建立新会话。页面显示首个失败原因。只在软件路径加载 `libsongguo_video.so`，复用随包的 libmpv。
- `software_output.cpp` 在原生工作线程等待新帧，复用一张位图。Kotlin 用平台画布写入 Flutter 纹理。按已知显示比例将输出长边限制为 1280 像素，尺寸未知时用 1280 × 720 画布。该上限只限制回退时的画面输出，不能据此推断解码负载或设备性能。

## 后续功能约束

- 片库按作品、分集、剪辑版本、来源分层。授权、文件可见、可跳转、可取流、可定位分别判断。网页线索仅可主动展开。模型只提议受支持的动作，播放端复核权限与有效会话。
- 搜索先返回本地结果。用户移动焦点后固定序号，异步追加不得挤走当前项。页面退出取消未完成的任务。无模型时原词检索仍可用。
- 发片仅发送详情，遥控指令限定目标会话。接力按请求号去重，目标端复核档案、配对、访问权和剪辑版本，同版本定位后回报首帧，发起端确认后暂停。超时先查状态，拒绝、离线、失败均保留原播放。
- 家庭服务可选。需要时新增 Rust 二进制 crate，依赖 `songguo-core`，先做设备协调和索引。真实路径、账号凭证留在本机。初始化不部署服务，不开公网入口。
- 仅限开发包的标识为 `dev.songguo.songguo`。发布前确认正式应用 ID、签名、隐私说明、图标母版和第三方依赖的实际分发许可，移除调试样片。
