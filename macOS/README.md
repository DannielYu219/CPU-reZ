# CPU-reZ for macOS

原生 AppKit 硬件查看器和跑分界面。窗口采用横向标签、分组读数和底部工具栏，支持浅色和深色外观。沿用本项目 AGPL-3.0 许可；这是社区实现，非 CPUID 官方产品。

## 构建与运行

需要 macOS 14 或更高版本以及含 macOS SDK 和 Swift 编译器的 Xcode 开发工具。以下命令均从仓库根目录执行：

```sh
sh macOS/build.sh
open build/CPU-reZ.app
```

默认构建 arm64 和 x86_64 通用应用，检查架构并验证签名。跑分使用 ARM64 NEON 或 x86_64 标量内核，不要求 SME。脚本优先使用 `CODESIGN_IDENTITY` 指定的身份，否则尝试本机可用的代码签名身份。没有身份时使用临时签名。可显式运行 `CODESIGN_IDENTITY=- sh macOS/build.sh` 构建不带管理员助手的版本。构建不包含公证或发布。

应用包含本目标所需的源码、测试和许可。可通过「工具 → 打开项目源码」访问，复制 Source 目录到可写位置后再构建，不要直接在签名包内修改文件。

## 使用

- ⌘1 至 ⌘8 切换 CPU、Caches、Mainboard、Memory、SPD、Graphics、Bench、About。⌘R 重新采集硬件信息。悬停查看来源，读数可选择、复制。
- CPU 可切换逻辑处理器。Caches 的列表和分组图依照系统实际报告生成。SPD 展示系统报告中的内存设备，Graphics 可切换显卡并查看对应显示器。
- 负载和虚拟内存每秒更新。打开 CPU 核心选择菜单会启动频率助手，并在每个核心后显示约一秒采样窗口内的频率；菜单展开时也会继续刷新。首次采样可能需要在「系统设置 → 通用 → 登录项与扩展」中批准。助手只运行固定的 powermetrics 采样命令。关闭应用结束本次采样；可在系统设置中禁用助手。未授权不影响其余页面和跑分。
- Bench 可选择线程数及 13 项 WoA、37 项 Windows CPU-Z 参考处理器，后者标有“X86 平台”。支持两阶段跑分或可停止的持续压力测试。跨平台分数仅供参考，见 [BENCHMARK.md](BENCHMARK.md)。
- 工具菜单可复制或导出文本报告，包含来源、设备记录和成绩。只导出选定字段，不附带原始系统报告、设备序列号或平台 UUID。离线资料范围及读取限制见 [HARDWARE.md](HARDWARE.md)。

## 验证

```sh
sh macOS/test.sh
# 在已安装 Rosetta 的 Apple silicon Mac 上另测 x86_64 路径
TEST_ARCH=x86_64 sh macOS/test.sh

APP=build/CPU-reZ.app/Contents/MacOS/CPU-reZ
"$APP" --light --snapshots build/review/light
"$APP" --dark --snapshots build/review/dark
"$APP" --self-test build/review/gui/result.json
```

测试包括离线机型、处理器及设备数据、频率流、跑分切换、取消与压力测试，arm64 还运行 NEON 对照。图形验证要求当前用户有桌面会话。截图模式输出八个标签页和核心分组图；自检执行完整跑分，另写入阶段顺序、实时进度计数、耗时、原始输出与进行中的截图。两种模式均不注册管理员助手。

Rosetta 只能验证转译环境和 x86_64 程序路径，不能代替 Intel 真机采样。
