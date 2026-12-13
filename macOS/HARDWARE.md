# 硬件数据和读取边界

应用离线运行。先采集本机读数，再用精确匹配的离线规格补充工艺、芯片代号、带宽等字段。未收录的芯片仍可使用硬件查看与跑分功能。「未提供」表示没有可靠读数，不能解读为零。实时读数区域的短横线表示尚无有效样本。

## 数据源

| 内容 | 来源及处理 |
| --- | --- |
| CPU、架构、核心与线程 | sysctl 的 `machdep.cpu.brand_string`、`hw.machine`、`hw.physicalcpu`、`hw.logicalcpu`、`hw.packages` 等。缺失时按字段回退到系统信息或 ProcessInfo。 |
| 指令集 | ARM 使用 `hw.optional.*` 特性位；Intel 合并 `machdep.cpu.features`、`leaf7_features` 和 `extfeatures`，去重显示。 |
| 缓存和核心组 | 动态枚举 `hw.nperflevels`、`hw.perflevelN.*`；没有分组时读取全局缓存键。用 IODeviceTree 的 `logical-cpu-id` 和 `cluster-type` 交叉检查核心数量。映射有歧义时不分配编号。图示表示性能组，不能用它推断物理位置或把重复的 L2 容量相加。仅非零 `hw.l3cachesize` 作为 L3，不以系统级缓存代替。 |
| 主板、固件和系统 | IOPlatformExpertDevice 提供制造商、主板、目标及平台标识；`SPHardwareDataType` 提供机型、固件、加载器等信息。系统版本来自 ProcessInfo 和 `kern.*`。 |
| 内存与 SPD | 容量来自 `hw.memsize` 或 ProcessInfo。解析 `SPMemoryDataType` 的统一内存和嵌套 DIMM 记录，保留空槽、设备速率、厂商和部件号。未读原始 SPD、时序表或实时 DRAM 时钟。 |
| GPU 与显示器 | 枚举 `SPDisplaysDataType` 所有设备及各自的显示器记录。只有与 Apple 芯片名称匹配的内建 GPU 才显示整机统一内存；它不是独占显存。 |
| 系统负载 | Mach 主机 CPU tick 差分和虚拟内存页计数。内存统计项可能重叠，不能直接相加。 |
| 时钟 | Intel 标称值来自系统，最高睿频来自厂商。Apple silicon 不将时基写成总线频率。Rosetta 的虚拟时钟、家族及缓存行不作硬件读数，改用原生 arm64 sysctl 读取；失败则省略。 |

CPU 页芯片图按系统报告的品牌、型号和架构绘制，悬停可查看完整名称。Caches 核心分组图中，`CPU 0` 等标签表示已核实的逻辑编号；`Core 1` 等标签只是组内物理核心的顺序，不代表系统调度编号。Intel 超线程不会增加图中的物理核心数量。若性能组核心数之和与物理核心总数不符，则改用全局核心数和缓存读数。

系统报告由后台进程获取，刷新时替换整个快照。报告只采用白名单字段，排除系统、显示器、内存序列号及平台 UUID。CPU 特性和设备名称取决于系统公开的字段。未读取主板传感器、电压或不可用的固件数据。

## 离线规格

- [Apple 芯片和机型表](Sources/ChipSpecifications.swift) 保留逐项来源。Apple 芯片按完整名称匹配，不从系列名称推导 Pro、Max 或 Ultra。工艺按 Apple 发布的制程节点列出；由多颗 Max 互连的 Ultra 节点依据相应 Max 芯片记录。
- [Intel 处理器表](Sources/IntelSpecifications.swift) 使用 Intel 产品规格页上的独立处理器编号，包含已核实的 Core 和 Xeon W 型号。包括后缀在内的编号必须完整匹配。基频、最高睿频和最大内存带宽为规格值，实际运行受整机配置等因素影响。
- M1 的 68.25 GB/s 是 [BabelStream 研究论文表 1](https://research-information.bris.ac.uk/files/314256436/paper.pdf) 列出的理论峰值。M3、M4 和 M5 Max 按匹配的 GPU 核数区分带宽；不能确定时只列备选规格。M6 仅在 [Mac mini](https://support.apple.com/en-us/128108) 和 [14 英寸 MacBook Pro](https://support.apple.com/en-us/148300) 的已知内存配置上列出对应值，其余只列上限。
- 机型表取自 Apple 机型识别页。相同机型标识可能覆盖不同芯片或年份，不用它单独推定实装 CPU 或 GPU。离线表不等于全部历史型号；可在 About 查看当前条目数。
- 可悬停查看来源，或导出报告取得匹配条目的完整网址。更新资料库时应附上原始规格链接及区分配置的测试；不要填入本机默认值。

### MacBook Neo 的 A18 Pro

仅当芯片名为 `Apple A18 Pro` 且机型为 `Mac17,5` 时使用 [MacBook Neo 规格](https://support.apple.com/en-us/126322)。机型标识来自 macOS CoreTypes 的 `com.apple.macbookneo-2026` 条目。Neo 和 [iPhone 16 Pro](https://support.apple.com/en-us/121031) 都有 2 个性能核和 4 个能效核，但 Neo 为 **5 核 GPU**，手机版为 **6 核 GPU**。Neo 的 16 核神经网络引擎、60 GB/s 内存带宽来自 Mac 规格页；[A18 Pro 发布资料](https://www.apple.com/newsroom/2024/09/apple-debuts-iphone-16-pro-and-iphone-16-pro-max/) 仅用于制程。

系统读数优先。缺少性能分组且系统报告 6 核 6 线程时，CPU 和 Caches 用「规格」标明参考布局，P1、E1 等仅表示组内顺序。缺少内建 GPU 核数或整个显卡列表时，Graphics 用「规格」标明参考核数，不给外接显卡套用该值。规格不会生成 CPU 编号、缓存容量或实时频率。

## 频率助手

Apple silicon 签名版可通过 SMAppService 注册随包助手。打开 CPU 核心选择菜单会启动或恢复采样；该菜单会把各核心类型与频率并列显示，并随主线程的一秒计时器更新。手动采样按钮可用于重试。助手只接受本机管理员组的固定采样请求，启动系统 powermetrics 的 CPU 和 GPU 采样。频率来自约一秒采样窗口，不是瞬时读数。每个 CPU 和 GPU 独立计时，超过四秒的旧值不再显示或导出；连接超时、断开后清空读数并允许重试。只有一块匹配的 GPU 时才关联其频率。助手未启用、权限不足或系统未返回受支持的文本行时，菜单显示短横线，其他信息和跑分仍然可用。
