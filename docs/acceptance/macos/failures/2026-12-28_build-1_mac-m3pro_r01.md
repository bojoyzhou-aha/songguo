# Mac r01：失败与阻塞明细

[同轮主报告](../reports/2026-12-28_build-1_mac-m3pro_r01.md) · [r02 复测清单](2026-12-28_build-1_mac-m3pro_r02.md) · [目录说明](README.md)

共同条件：2026-12-28，mac-m3pro，macOS 26.6.2；计划包 `dev.songguo.songguo` / `0.1.0+1` / Release；源码与规范 `23a443bcce62824e735c7d13f0746033fb6b7f03`。两次均未生成可验收的最终包，不涉及播放样本。原始证据位于 `private/macos/2026-12-28_r01/`，不公开原始环境路径。

## MAC-F01：CocoaPods 缺失

| 字段 | 记录 |
|---|---|
| 类型、严重程度 | 环境/原生依赖准备；高，阻断 MAC-07 编译门槛 |
| 前提与复现 | Flutter 3.50.4 已获取锁定依赖，`pod` 不可用；运行 `RUSTUP_TOOLCHAIN=1.100.0 flutter build macos --release --no-pub` |
| 预期 | 原生播放插件完成依赖解析与链接 |
| 实际与退出码 | `media_kit_libs_macos_video`、`media_kit_video` 不支持 SPM，回退 CocoaPods 时失败；外层退出 1 |
| 证据与影响 | E06；无法进入后续安装与运行测试 |
| 当轮状态 | 失败；不是产品运行缺陷 |
| 处理 | 安装 CocoaPods 1.17.0；审查并提交 Mac Podfile、锁文件、xcconfig、工程及 workspace 集成，提交 `2e11ecd8b9d05dacc4495ef3aa1e89f974a2b63b` |
| 复测 | [r02](../reports/2026-12-28_build-1_mac-m3pro_r02.md) E11 构建成功，前置问题已解决；原失败保留 |

## MAC-F02：缺少 Intel Rust 目标

| 字段 | 记录 |
|---|---|
| 类型、严重程度 | 环境/工具链目标；高，阻断 MAC-07 双架构编译 |
| 前提与复现 | CocoaPods 已可用；Rust 1.100.0 只有本机 ARM 目标；再次执行同一 Release 构建 |
| 预期 | `songguo_bridge` 的 arm64、x86_64 目标均能编译并进入包 |
| 实际与退出码 | `x86_64-apple-darwin` 编译 E0463，找不到 `core`；hook 退出 255，外层退出 1 |
| 证据与影响 | E09；原生资产构建失败，不能验证应用运行 |
| 当轮状态 | 失败；不是 Intel 真机运行失败 |
| 处理 | `rustup target add --toolchain 1.100.0 x86_64-apple-darwin`，见 E10；指南补充双目标要求 |
| 复测 | [r02](../reports/2026-12-28_build-1_mac-m3pro_r02.md) E11/E37 证明双架构包及桥接库构建成功；Intel 实体设备仍未测 |

其他用例因未执行保留“未测”，不另制造产品缺陷。后续功能依赖及人工复核事项见 r02 清单。
