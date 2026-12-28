# 松果 3 测试指南

[用例与报告索引](README.md) · [公共用例](common/README.md) · [验收门槛 A0–A13](../acceptance.md)

## 1. 目录与职责

```text
docs/
  acceptance.md                  验收门槛，不存逐轮结果
  baseline.md                    2026-12-27 Android 工程回归历史
  evidence/                      已有脱敏截图，不用新截图覆盖历史
  acceptance/
    TESTING.md                   本指南
    common/                      四端复用的功能、样本与质量用例
    macos/
      README.md                  Mac 环境与执行入口
      cases.md                   Mac 专属适配用例
      reports/                   每轮完整报告、模板与索引
      failures/                  与报告同名的失败/阻塞清单
    ios/                         iPhone 环境、专属适配用例和 reports/
    android/                     Android 手机适配用例和 reports/
    tv/                          TV 遥控适配、红线和 reports/
private/                         忽略提交的原始日志、媒体、CSV、报告草稿
```

公共目录定义业务预期，各端只补输入方式、系统权限、生命周期、显示及分发差异。一次完整平台测试 = 本轮适用公共用例 + 本端专项；只测专项不能判定公共功能通过。公共逻辑改动在四端分别执行，不以“共用 Flutter/Rust”替代端上证据。报告模板的记录行可以重复，用例步骤只维护一份。

原有 `AND-*`、`MAC-*`、`IOS-*`、`TV-*` 编号保留，新增公共编号 `COM-*`。旧报告按当时规范解释，不因公共用例拆分而重写。新增功能写公共用例还是端专项，按是否依赖操作系统行为判断。

### 本次交付如何查找

| 要找的内容 | 入口与保存规则 |
|---|---|
| 可复用功能步骤 | [common/README.md](common/README.md)，共 39 条；各端不复制步骤 |
| 平台特殊适配 | [macos/cases.md](macos/cases.md)、[ios/cases.md](ios/cases.md)，各 13 条；Android/TV 保留原入口 |
| Mac 当前实际结论 | [r02 完整报告](macos/reports/2026-12-28_build-1_mac-m3pro_r02.md)；包含构建身份、逐项状态、统计与收尾 |
| 失败、阻塞、复测条件 | [r02 独立清单](macos/failures/2026-12-28_build-1_mac-m3pro_r02.md)；与主报告同名、双向链接；r01 构建失败保留历史 |
| 可公开画面证据 | [截图索引](../evidence/macos/2026-12-28/README.md)；按日期/轮次追加，不覆盖旧图 |
| 原始证据和本机包 | `private/macos/2026-12-28_r01/` 的 E 编号日志、脚本、截图及 ZIP；均忽略提交。可运行包为 `build/macos/Build/Products/Release/songguo.app` |
| 下一轮 | 在 `macos/reports/` 与 `macos/failures/` 同时新建递增轮次文件，更新两处 README 索引；不能直接修改旧轮为通过 |

## 2. 先确认实际能力

以下为 2026-12-28 阅读源码、既有测试和报告得到的范围；代码能力不等于完整实测通过，实际执行以对应轮次报告为准。

| 范围 | 当前依据 | 本轮如何选择 |
|---|---|---|
| 六部示例作品、关键词交集、空结果、清空、迟到响应 | `songguo-core`、桥接与 Widget 测试 | 执行 COM-C01–C06；C05、C06 需要注入测试 |
| 包内 MP4/MKV 枚举、libmpv 样片页、状态显示与释放 | `samples.dart`、`mpv_probe.dart` | 执行 COM-P01–P04；P04 需要故障环境 |
| Android API 28、35、TV API 36 | [基线](../baseline.md)和冒烟脚本 | 仅该历史 Debug 构建的模拟器功能回归通过 |
| Android API 37.0、37.2 | 同一基线 | 历史播放黑屏，SG-01a 未完成；不能删除失败轮次 |
| Apple 宿主 | Xcode 工程、plist、entitlements；[Mac r02](macos/reports/2026-12-28_build-1_mac-m3pro_r02.md) | Mac Release 已编译并有 ARM 实体设备部分实测；Intel 运行、iOS 编译/真机及完整验收仍未完成，不套用 Android 或 Mac 结论 |
| 系统选片、SMB、真实片库、播放指标、字幕策略、家庭协作、Agent、发布 | SG-02–SG-14 未完成 | 用例为后续验收设计；依赖未落地时记“阻塞：未实现 + SG 编号”，不伪装入口或计通过 |

用例“阶段”中的“当前”表示已有实现可回归，不表示 Apple 已通过；“注入”表示需测试桩或专门故障构建；`SG-*` 表示依赖任务。缺少能力不是“不适用”。仅产品范围明确排除、设备确实不支持且经确认的项目可列为“不适用”，记录理由与确认人，不计入通过数。

## 3. 环境、构建与执行

所有命令从仓库根目录运行。工具链以 [README](../../README.md) 和 Makefile 为准，不在本指南另行升级版本。

```bash
git status -sb
git rev-parse HEAD
make next
make check
```

保留现有工作区修改，记录被测源码提交号、是否有未提交差异及差异的受控编号。`make check` 包括真实 Rust 动态库桥接、Flutter 和 Python 检查，但不验证 Apple 链接、系统权限、签名或视频画面。注入用例不得冒充在生产构建的手工测试。

### macOS

当前播放插件仍需要 CocoaPods，不能只准备 Swift Package Manager。先确认 `pod --version`；缺少时按本机批准方式安装，例如已有 Homebrew 时运行 `brew install cocoapods`。Release 默认生成双架构，Rust 目标必须装在实际使用的工具链下：

```bash
rustup target add --toolchain 1.100.0 aarch64-apple-darwin x86_64-apple-darwin
export RUSTUP_TOOLCHAIN=1.100.0
```

`rust/rust-toolchain.toml` 不会自动约束根目录的 `make check`，需确认根目录 `rustc --version` 也为项目要求版本。Flutter 首次获取插件时可能补建 Podfile；Mac 的 Podfile、锁文件及宿主集成应一同审查，不提交 `Pods/`、SDK 缓存或开发机路径。

```bash
make deps
flutter devices
flutter run -d macos
flutter build macos --release
flutter run --profile -d macos
```

Debug 仅用于调试。真机验收使用可核验的 Profile 或 Release，分别记录构建日志、实际运行包的版本、签名及架构。按 [Mac 说明](macos/README.md)核对构建配置，尤其 Profile 与 Release 的沙箱权限差异。不要用 Debug 跑通网络就宣布 Release 支持。

### iOS

```bash
make deps
flutter devices
flutter build ios --release --no-codesign
```

无签名构建只检查编译和链接。真机安装前，在 Xcode 的 `ios/Runner.xcworkspace` 配置已授权的开发签名，随后用真实设备 ID：

```bash
flutter run --profile -d <设备ID>
```

尖括号为占位符，执行时替换。签名、安装、启动和播放分别记结果。模拟器不能证明真机硬解、温升、音频路由或分发通过；不得为测试修改被测包身份却继续沿用旧包的报告。

### Android 手机与 TV 模拟器

```bash
make apk
make verify-apk
make emulator API=28
```

等待启动，在另一终端运行：

```bash
make smoke API=28
API=28 bash tools/android.sh stop
```

依次改为 `API=35`、`API=37`，电视模拟器使用 `TV=1`；API 37.2 在启动、冒烟和关机三处均加 `IMAGE37=37.2`。一次只运行一个模拟器，用同一 APK。专用镜像和证据目录见 [README](../../README.md)。

**上述 `make smoke` 和 `tools/android.sh` 设备调试流程不可用于实体电视。** 实体 TV 必须先读 [TV 红线](tv/README.md)，全程无 ADB，批准的非 ADB 安装、独立授权遥控、实际屏幕和声音取证；缺条件立即记阻塞并执行 TV-F03 收尾。Android 实体手机的 Profile 启动见 [手机说明](android/README.md)。

## 4. 组合执行与覆盖

| 层次 | 必测范围 | 顺序和停止条件 |
|---|---|---|
| 当前基础回归 | COM-C01–C06、COM-P01–P04 + 本端标为“当前/注入”的专项 | 构建身份 → 冷启动 → 固定查询 → 样片动态画面 → 两次返回 → 再打开 → 生命周期；身份不明停止 |
| 功能验收 | 上述 + 与本轮 SG 任务对应的公共用例和端适配 | 先确认依赖和样本；未实现项逐条记录阻塞，不把基础回归称为完整验收 |
| 性能与媒体 | COM-P07、P08、COM-Q01、Q02 | 实体设备、相同样本和独立会话；S0 不能进入性能/音频统计 |
| 发版 | 全部适用 A2–A13、本端 P0、COM-Q03–Q05 | 任一必测失败、阻塞、未测、证据缺失，均保持待验收；P1 遗留须有负责人和复测计划 |

Mac 当前专项部分：MAC-01–MAC-03、MAC-06–MAC-09、MAC-11；MAC-02 中未来快捷键另见 MAC-10。iOS 当前专项部分：IOS-01、IOS-02、IOS-04、IOS-05、IOS-07–IOS-09、IOS-12；中断策略未确定的断言仍需标阻塞。详见各用例“阶段”和前提，不按区间直接推定全部通过。

首次硬件覆盖建议：Mac 分 Apple Silicon、Intel（仅承诺支持时），分别记录架构；iPhone 覆盖有安全区机型、小屏及声明最低系统，不能取得时明确缺口。工程声明的最低系统不等于已实测兼容。外接显示器、蓝牙和网络变化单列条件，不能与基础条件混算。

## 5. 样本、计量与证据

公共样本见 [公共用例说明](common/README.md)。每个媒体样本保存授权说明、受控代号、校验值、编码、分辨率、帧率、音轨、字幕及正确答案。私人媒体不进入 `assets/`，Git 忽略不阻止 Flutter 打包。

画面、进度启动、真实首帧、硬解和音频是独立判断项。Android 曾出现进度 598 ms 仍黑屏，Apple 也必须取动态画面证据。S0 在约第 2、3 秒各取一帧；定量阈值仅用于同图案的直接截图，外拍不套用像素阈值。画面失败时区分截图链路、解码器和输出故障。

性能严格按 A3：同条件预热一次，至少 20 次独立播放；首帧必须是画面实际呈现，不是诊断栏“进度启动”。每个 CSV 只放一组条件，列头沿用 [runs.csv](../runs.csv)，`source` 只支持 `local/smb`。先复制表头到 `private/` 再测，保留失败轮次：

```bash
make score CSV=private/runs.csv
```

无有效指标或存在崩溃、超时、黑屏时，保留失败证据和轮次，不通过删行、补填虚构数值凑满 20 条。当前评分器不接收空指标，无法表达的失败写入逐轮报告，该组不能仅凭其余行的评分判通过。`make score` 不证明硬解证据、长播、HDR、音频或 UI 通过。

证据命名建议：`E-平台-轮次-用例-序号`，对应实际画面/声音、诊断日志和时间轴。硬解同时需要当前会话解码器与平台证据；属性未知就保留未知。日志、录像、CSV、原始崩溃报告放仓库外或 `private/`，公开报告仅保留脱敏描述与受控编号。

## 6. 报告、缺陷与收尾

1. 从本平台 `reports/TEMPLATE.md` 建立本轮报告，列出公共和专项的完整执行清单、用例规范提交号。模板已列当前公共回归；计划范围内其余用例按 ID 逐行追加，不能用一行“全部通过”代替。
2. 每行填写起点、实际步骤、样本、预期引用、实际结果、画面/声音/耗时、证据、状态和缺陷编号。状态只用未测、通过、失败、阻塞；未实现用阻塞并链接任务。有效“不适用”在范围表单列并说明理由。
3. 记录构建/签名/安装/启动各门槛。统计公共与专项的 P0/P1 通过、失败、阻塞、未测，分母为本轮批准范围，另列排除项。通过数不代表发布结论。Mac 将失败和阻塞单列在 `macos/failures/` 的同名文件，主报告与清单双向链接；主报告仍保留所有状态，不能因拆分隐藏失败。
4. 复测新建轮次、链接上一轮，不覆写失败记录。跨端填写相同联测编号，四端接力的 12 个方向按方向独立记录，两端证据相互链接。
5. 结束后退出播放、确认无后台叠音和残留会话，核对源文件未改写，撤销测试授权，恢复网络、音量和电源状态。TV 无论中途是否失败都执行 TV-F03。
6. 按 [归档规则](README.md)提交脱敏报告。文件名 `YYYY-MM-DD_build-构建号_设备代号_r01.md`，日期按北京时间，设备代号不含序列号。先提交用例规范，再以该提交作为执行基准。报告提交与被测代码提交分别记录；仅整理文档不勾选 SG 开发或硬件验收任务。

## 7. 来源与迁移

| 来源 | 本次复用方式 |
|---|---|
| [Android 历史报告](../baseline.md)、[截图目录](../evidence/) | 动态画面、空结果、回退与黑屏反例进入 COM-C03、COM-P02、P03、AND-05 |
| [Android 冒烟脚本](../../tools/smoke_android.py) | 专用设备校验、画面阈值、两次返回进入公共回归；ADB 操作只留在模拟器流程 |
| [Rust 核心](../../crates/songguo-core/src/lib.rs)、[桥接测试](../../test/bridge_test.dart)、[Widget 测试](../../test/catalog_test.dart) | 固定 ID、顺序、交集筛选、旧响应隔离进入 COM-C01–C06 |
| [样片实现](../../lib/src/playback/samples.dart)、[样片测试](../../test/samples_test.dart)、[播放实现](../../lib/src/playback/mpv_probe.dart) | 样片枚举边界、错误、退出释放进入 COM-P01–P04 |
| 原 AND-01–04、MAC-01–06、IOS-01–06、TV 29 项 | 保留编号和专项入口，公共业务预期改为引用，新增端上细节，不迁移历史结论 |
| [架构](../architecture.md)、[任务](../todolist.md)、[A0–A13](../acceptance.md) | 标识未来依赖，统一性能、权限、接力、隐私和发布门槛 |
