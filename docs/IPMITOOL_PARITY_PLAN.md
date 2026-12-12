# ipmitool parity plan / ipmitool 完整对齐计划

[English](IPMITOOL_PARITY_PLAN.en.md)

状态：**P1 参考构建/用例、选定只读实现及 Chassis `00/02` 电源控制已获准推进；尚未完整一致，其他有状态阶段未获授权。**

ipmitool 兼容性计划覆盖完整的参考实现；当前已获准推进参考构建身份固定、逐项用例、差分验证、无歧义的只读修正及限定电源控制。不操作真实设备，不开发其他有状态控制，不变更认证或报文校验策略，不发布 Mooncakes。
该兼容性目标覆盖参考版本的全部功能与可观察行为；当前 moonipmi 是以只读为主、含显式机箱电源控制但仍有明显缺失及已知差异的子集，不能称为 ipmitool 的完整替代品。

## 协议符合性目标

项目的长期目标是完整满足 [IPMI v2.0 Rev. 1.1（含 E7 勘误）](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf)
对主机端系统管理软件（SMS）和远程管理客户端这两类角色的要求。这不是当前版本的符合性声明，
不包括实现或认证 BMC 固件，也不代表已经获得第三方认证。

1. 按条款为两个角色建立矩阵，覆盖系统与远程接口、传输和会话、认证与权限、标准命令及数据格式、完成码和错误处理。
   每项记录适用角色、接口、条件和判断依据；不能用当前已支持的接口、套件或命令限定矩阵。
   可选项与不适用项分别标明。
2. 逐项记录实现状态、可复跑的用例、所测版本、环境和结果。默认保持只读；如需验证规范要求的有状态操作，
   只在明确授权的隔离实验环境中进行，事先确定目标、权限和操作范围。
3. 两个角色的所有强制项、条件满足的适用项和已选择支持的可选项均通过，且适用项没有未关闭的缺失、差异或阻塞，
   才能声明符合规范。厂商专有 OEM 功能和 DCMI 扩展不属于核心规范终点；但核心规范对这两个角色规定的扩展发现和报文处理要求仍须验证。

下文的 ipmitool 矩阵衡量互操作性，不是标准条款矩阵。即使与参考实现完全一致，也要有证据证明实现符合相应规范条款。

## 1. 固定参考与审查边界 / Reference

| 项目 | 固定值或处理规则 |
|---|---|
| 参考项目 | `ipmitool/ipmitool`，版本 **1.8.19**；沿用已有对照基线，不跟随主分支或系统软件包升级 |
| 标签 | `IPMITOOL_1_8_19`；annotated tag 对象 `259e69af5d72fd57cddf8f3aa9783e4acc406dc0` |
| 解引用后的源码提交 | **`19d78782d795d0cf4ceefe655f616210c9143e62`** |
| moonipmi 盘点提交 | `355682ea7fdaa8355747c901601a41569570f33f`；后续实现必须重新绑定确切提交与验收结果 |
| 功能全集 | 源码注册的 **38 个命令入口**、额外的 `help`、**12 个条件编译接口**、全局选项/OEM profile、独立程序 `ipmievd`，以及相关文件、数据和配套脚本行为 |
| 编译条件 | 以全部构建变体的并集保留需求；不能用 macOS 或某个最小构建中没显示的命令缩小全集 |
| 版本更新 | 改参考版本须单独审查差异、更新清单并重跑受影响的验收；不得把 1.8.19 结果外推到其他版本 |

标签对象与提交已通过 GitHub 只读接口核对。可审核清单见
[源代码入口清单](ipmitool-parity-inventory.json)，逐项范围见[验收矩阵](IPMITOOL_PARITY_MATRIX.md)。
38 个入口包含 `bmc` 别名、`power` 快捷入口、未显示描述的 `echo` 及受 `HAVE_READLINE` 控制的 `shell`。
`help` 由通用分发器处理，不能仅统计注册表或手册的帮助示例。

**源码固定不等于所有参考构建均已冻结。** 无补丁参考构建及历史 CI 构建流程见 [P1 证据](IPMITOOL_REFERENCE.md)；全依赖/平台及全部接口构建仍未完成。
P1 必须记录源码/补丁与二进制哈希、OS/架构、编译器、configure 参数、`config.h`、OpenSSL/FreeIPMI/readline/libsystemd 版本、
默认接口、全部启用接口、`ENABLE_ALL_OPTIONS`、`HAVE_CRYPTO_SHA256` 和 `ENABLE_FILE_SECURITY`。
发行版补丁、IANA 厂商数据、OEM 描述文件和环境变量均会影响结果；现有 `ipmitool -V = 1.8.19` 的测试记录不能替代这些资料。

参考源码有文档与实现差别。例如手册将套件默认值描述为 17，但
[lanplus 的选择函数](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/lanplus/lanplus.c#L3366)
会优先选择 17，并存在回退到 3 的分支。密码套件 0..17 有映射表，也不能据此断言每种组合在每个加密库构建上都能成功。
验收以固定构建的实际行为为准，并保留源码和手册冲突记录。

## 2. “一致”的验收合同 / Observable contract

完整目标需要可兼容调用的 CLI 层及库能力。只有 typed API 返回相同的少数字段，不足以对齐 ipmitool。
每个矩阵项必须继续展开为 `入口 × 子命令 × 参数/默认值 × 接口/构建 × 权限 × 设备能力 × 成功/失败路径` 的叶用例。
矩阵中的功能组是审查和跟踪单位，不是假称已经枚举所有参数取值或完成穷尽测试。

每个叶用例同时检查以下可观察面：

1. **调用与输出**：参数顺序、别名、默认命令、大小写/前缀处理、帮助、stdout/stderr 分流、退出码、CSV、数值精度、文本、排序、空值、错误及警告。
2. **通信**：发现请求、权限协商、地址/LUN/桥接、命令与 payload、分块、完成码、重试次数/间隔、超时、重复响应处理、关闭会话及取消行为。
3. **副作用**：BMC 状态改变、是否发送额外请求、生成/覆盖的文件、终端模式、信号处理、日志、后台进程和退出后的资源。
4. **平台行为**：该构建真实提供的接口、默认接口、选项集、依赖缺失和设备不可用时的错误；一个平台的结果不替代其他平台。

在固定 `LC_ALL=C`、`TZ=UTC`、受控当前时间、固定数据文件及相同初始设备状态下比较输出。
另设非默认时区、`-Z`、locale、环境变量和 TTY/非 TTY 用例，不能用固定环境掩盖这些功能差异。
优先逐字节比较 stdout/stderr/导出文件；协议中的 nonce、session ID、随机 IV 等只能做明确字段的关联校验，
不得删除整个报文或输出行。耗时比较使用有依据的容差，同时精确比较重试/等待状态机，不能要求两次运行的墙钟时间完全相同。

任何允许的归一化、程序名称/版本显示差别或故意保留的保护都须单独列出并由用户决定。
只要有一项可观察差异被保留，就只能声明具体范围的兼容性，不能声明“无缺失、无差异”。
ipmitool 中不可复现的未定义行为、崩溃或对环境偶然依赖的表现要作为阻塞项记录，不能承诺复制内存错误。
有限测试也不能证明所有未知硬件、所有输入的绝对等价；最终声明必须限定参考提交、构建、环境和已验收场景。

## 3. 当前能力与证据 / Current baseline

| 已有内容 | 当前证据 | 不能据此得出的结论 |
|---|---|---|
| native/OpenSSL 3，RMCP+ suite 17，User 权限，认证/完整性/防重放，单在途 UDP 请求 | 原生测试、独立 Python 合成握手/交互、既有 Linux/macOS CI | 不覆盖其他认证、接口、权限、重试和默认行为 |
| Device ID、Chassis Status、raw Sensor Reading | 同一 Python 模拟器上 30 项三客户端对照，记录在 [COMPARISON](COMPARISON.md) | 这 30 项不是全部命令，也不验证 CLI 全输出 |
| SDR 仓库与 Full/Compact 部分解释 | 历史 SDK 33 项输出对照、9 项仓库边界；直接 CLI 85 次执行/52 叶项。选定 `sensor get`、固定公式、显式标准 `0x70` 因子或阈值、单设备计数和单记录均有[针对性合成复跑入口](READ_ONLY_VERIFICATION.md)；[SDR](SDR.md) | 不代表全量命名/清单、任意 Device SDR 发现与遍历、自动动态或 OEM 换算、共享/桥接、完整参考对齐或阈值写入 |
| SOL 配置及载荷状态 | 读取选定字段和已报告的载荷实例状态；[进程内检查](READ_ONLY_VERIFICATION.md) | 不支持激活、串口数据流、交互会话、写入或实机验证 |
| 机箱能力/重启原因、基础 FRU、SEL | 原诊断 62 次执行/24 项映射；直接 FRU/SEL CLI 88 次执行/53 叶项，含分配信息、阈值/离散及 OEM 输出；[DIAGNOSTICS](DIAGNOSTICS.md) | 完整编码/事件语义、自动发现、其他 CLI、写入及实机仍缺失；FRU 读取策略、分配失败与一致性检查保留差异，不合并为覆盖率 |
| 自检/全局使能/看门狗/通电计数读取 | [管理状态 127 次执行](MANAGEMENT.md)，含 56 项输出、8 项完成码错误映射、11 项本库边界及 1 项显示差异 | 仅类型化 API；CLI、控制、硬件仍缺失；通电计数 float 显示有差异 |
| GUID 与六项系统信息字符串读取 | [身份信息 180 次执行 / 94 叶项](IDENTITY.md)；新增身份 CLI 197 次执行 / 99 叶项：97 项全等、1 项 signed-char 差异、1 项安全边界 | 严格 SDK 保留边界；GUID 时间及 System Info 文本/分块/正完成码 CLI 已对齐，其他构建/权限/OEM 与实机仍待验收 |
| 通道信息/访问策略/套件列表读取 | 原 SDK 178 次执行 / 108 叶项；直接 channel info/getciphers CLI 198 次执行/99 叶项，含 77 项输出及请求序列对照；[CHANNEL](CHANNEL.md) | C20 部分实现；getaccess 见下行，authcap/控制/写入及实机仍缺失；多未知算法别名、畸形前缀和部分输出有差异 |
| 用户权限/名字/记录/枚举 | 原 SDK 174 次执行 / 104 叶项；直接用户/访问 CLI 130 次执行/67 叶项，含 55 项输出及请求序列对照；[USERS](USERS.md) | C19/C20 仍部分实现；控制/非 ASCII 名字与失败后部分输出有差异，写入/密码测试/其他通道 CLI/实机缺失 |
| 会话信息/枚举 | 原 SDK 283 次执行 / 186 叶项；直接 session info CLI 360 次执行/180 叶项，含 126 项输出及请求序列对照；[SESSIONS](SESSIONS.md) | C21 仍部分实现/有差异；PPP 端口、非法长度和部分输出保留差异，handle 截断已对齐；完整默认行为/其他传输/实机缺失 |
| 认证能力/LAN 统计 | 原 SDK 291 次执行 / 158 叶项；直接 authcap CLI 200 次执行/100 叶项，含 94 项输出及请求序列对照；[NETWORK_STATUS](NETWORK_STATUS.md) | C04/C20 仍部分实现/有差异；authcap 完成码回退已对齐，SDK 默认仍单次查询；严格长度及其他 LAN 范围见下文 |
| LAN IPv4、配置采集、告警及发现 | [IPv4](LAN_IPV4.md)、[21 项原始字段](LAN_CONFIGURATION.md)、[告警目的地](LAN_ALERTS.md)、[自动通道选择](LAN_DISCOVERY.md)、[只读 print CLI](CLI.md) | 已定义 print 文本/失败行为已对齐；不安全短响应、写入、所有认证方式及实机仍待验收 |
| LAN 策略、IPv4 头及 ARP | [套件与锁定字段](LAN_POLICY.md)、[头部及 ARP 字段](LAN_IPV4_HEADER_ARP.md) | 选定 SDK 字段及完整 print CLI 已覆盖；不安全短尾部、其他 LAN 行为与实机仍待验收 |
| 机箱及 SEL | [诊断字段检查器](DIAGNOSTICS.md)覆盖 41 次执行、31 项映射 | 完整 SEL 解释、其他布局、通道格式和实机仍待验收 |
| 只读 CLI | [LAN、管理、机箱及启动命令](CLI.md)、[Device ID 身份](MC_INFO_CLI.md) | 其他选项、长度、错误与清理行为及实机权限仍待验收 |
| 启动参数和邮箱 | [启动参数 SDK](BOOT_OPTIONS.md)、[邮箱块 SDK](BOOT_MAILBOX.md)和[十六进制输出](BOOT_MAILBOX_CLI.md) | 邮箱文本、枚举、写入及 Operator 实机权限仍待完成 |
| IANA 名称 | [配置查找和独立参考数据](IANA_NAMES.md) | 完整表供应、再分发及缺失或坏表的失败语义仍待确定 |
| 请求者地址宽容策略 | 24 项报文策略对照 | 已知对 responder、netfn/LUN、IPMI checksum 的处理仍与参考不同 |

实现提交 `81a7728` 的[确切 CI](https://github.com/pangbit/moonipmi/actions/runs/42971333879)在 Ubuntu 24.04 和 macOS 15 通过。
该提交的两个任务均执行 native 检查、测试、构建和本地模拟交互。只有 Linux 任务包含 ipmitool、Go、SDR、诊断和地址对照。
固定 go-ipmi BMC 缺少 Get Sensor Reading，完整三读未通过；它也不是全功能基准。
没有真实 BMC、完整平台认证或外部安全审计证据。[P1 指南](IPMITOOL_REFERENCE.md)说明了如何用绑定哈希的参考程序复现上述子集检查。

## 4. 分阶段实施建议 / Stages for review

**P0 已交付，P1 及沿用套件 17/User 会话的选定读取已获准且进行中。Chassis `00/02` 与 `00/04` 已单独获准并完成合成验证；其他安全及重大兼容取舍待审核，其他有状态控制开发仍被禁止。**
P2/P3 的只读工作也不能借 `raw`、诊断或预留操作顺带启用任意写命令。

| 阶段 | 交付物及依赖 | 阶段验收门槛 |
|---|---|---|
| P0：盘点与合同（已交付） | 固定源码、入口清单、矩阵、资源与行为冲突、审核事项 | 38/38 注册入口、12/12 接口均可追溯；明确所有项未完成完整一致验收；仅文档变更 |
| P1：冻结构建与差分框架 | 进行中：首个 profile、71 个参考叶项状态及 24 项诊断映射；继续冻结参考构建/依赖；建立独立模拟器和 argv/输出/报文/状态记录格式；将所有矩阵组展开叶用例 | 实际参考程序逐叶运行；help/源码分支/配置表相互校验；每个未知和跳过项有原因；不通过生产运行取证 |
| P2：CLI、会话和传输 | 依赖 P1 与 K01..K10 决策；兼容 CLI、配置/身份/错误、接口抽象、桥接、认证与重试；各本地驱动先模拟 | O/T/X 行逐项差分；安全冲突未决定的用例保持阻塞；上游不支持的组合要匹配其失败行为，不伪造成功 |
| P3：完整读取与离线处理 | 已沿用现有传输实现选定[管理状态读取](MANAGEMENT.md)和[身份信息读取](IDENTITY.md)；剩余工作依赖所需 P2 接口；补齐 SDR/sensor/FRU/SEL、MC/channel/user/session、网络配置读取、DCMI/NM/OEM 读取与文件解析 | 所有只读叶用例包含边界/坏数据/缺失能力/权限不足；不把 raw 保留当成已解释；文件与文本输出也必须验收 |
| P4：标准有状态控制 | **仅 Chassis `00/02` 与 `00/04` 已获准并完成首轮**；其余电源/启动/复位、账户与通道/LAN、阈值、SDR/FRU/SEL 写入、事件/PEF/firewall 等待另行批准 | 先在可重置模拟器逐步验证副作用、失败点、重复执行、掉线和状态不确定；真实设备另行授权；不可假定操作都可回滚 |
| P5：交互与长连接 | 另行批准后，SOL/ISOL/TSOL、shell/exec 完整会话语义、ipmievd | PTY、逃逸字符、重传、流控、keepalive、信号/退出恢复、事件重复/丢失与守护进程测试；监听与开启事件通知也要记录副作用 |
| P6：平台扩展与固件 | 另行批准后，完成 PICMG/VITA、DCMI/NM 控制、Sun/Dell/Kontron OEM、HPM/FWUM/IME | 特定模拟器、合法固件样本和厂商状态机；升级/激活/回滚/断电中断等必须独立验收；不以 generic raw 替代功能 |
| P7：跨平台与硬件关闭缺口 | 平台构建工作可在前期分支推进；真实硬件部分须另获明确目标/账户/操作授权，依赖相应功能模拟通过 | 每个接口/设备族/权限组合有对照证据；不支持、未实现、无设备、编译失败保持可见；满足下述完成条件后再审查声明 |

没有硬件和平台资源清单前不承诺日历工期。P1 完成后按叶用例数量、厂商资料及设备可得性给出分批估算。
Mooncakes 发布是独立的用户手动决定，不属于这些阶段的自动动作。

## 5. 平台、硬件与权限资源 / Required resources

| 验证环境 | 要解决的问题 | 当前状态 |
|---|---|---|
| Ubuntu 24.04/macOS 15 native | 重建参考 profile 与 MoonBit；覆盖 CLI、lan/lanplus、加密库与 readline 差异 | 旧版工作流在两个平台均配置了四接口 profile。[当前离线 CI](QUICKSTART.md#offline-review)不构建参考程序。更广的 profile 未冻结。macOS 不能验证本地 Linux 驱动 |
| Linux/FreeBSD 主机 + OpenIPMI/FreeIPMI/IMB | ioctl/驱动 ABI、设备选择、权限、内核异步事件 | 缺少相应完整构建和设备证据；即使模拟通过仍未完成实机验收 |
| Solaris 9/10 对应系统 | `lipmi`/`bmc` 的头文件、驱动与 ABI；默认选项可能受构建限制 | 工具链/OS/设备均待提供，不能标记“不需要” |
| Cygwin、AIX 及其他上游 configure 分支 | 明确上游实际可构建组合与 MoonBit native 移植可行性 | 未验证；不把 Cygwin 等同于 Windows 原生支持；阻塞全集承诺 |
| OpenBMC 环境 | D-Bus 服务、libsystemd、策略/身份与错误 | 当前无证据；先私有模拟服务，之后另行授权设备 |
| 串口与 AMI USB 设备 | serial-basic/terminal、波特率/系统模式；USB OEM 传输、设备权限 | 当前无证据，不能以普通 UDP 模拟替代接口验收 |
| 通用 IPMI 1.5/2.0 BMC、桥接/卫星 MC | 协商、各密码套件、Kg、厂商 quirks、设备动态行为 | 没有真实设备验证；同型号不同固件也要记录版本 |
| Sun/Oracle、Dell、Kontron、Intel NM/ME、PICMG/ATCA、VITA | OEM/扩展、固件格式与恢复路径 | 型号、固件、授权、维护窗口、恢复设备均未落实 |

远程权限至少覆盖 NULL/匿名情形及 CALLBACK、USER、OPERATOR、ADMINISTRATOR、各 channel/user/payload 限制和拒绝路径。
这是对参考能力的盘点，不表示本轮允许匿名或高权限访问。各命令的最低权限须依据参考请求和目标策略实测，不能一概假定读取都允许 User、写入都只需 Operator。
本地接口取决于 OS 设备节点、组、ACL 或 D-Bus 策略，不等同于远程 Administrator；不无条件使用 root。
固件和 OEM 还可能要求厂商角色、物理跳线或特定固件状态，必须单独登记。

## 6. 必须审核的行为冲突 / Conflicts

以下是当前实现/既有安全约束与完全一致目标之间的具体冲突，不是本轮修改安全行为的许可。
如用户选择保留差异，矩阵记为 `DIVERGENT`，全量一致目标仍未满足；不能从分母里移除。

[统一裁决汇总](PARITY_DECISIONS.md)链接 GUID、精度、部分输出、套件列表及安全实测证据和建议。其他命令族的 CLI 决策仍待作出，大计数 API 精度按用户指示保持现状。

| ID | 参考行为或待测分支 | 当前差异与需要的决定 |
|---|---|---|
| K01 | LAN 1.5、NONE/较弱认证、lanplus 套件选择与回退、Kg、NULL 用户/密码 | 当前仅 suite 17、非空凭据、无降级。决定是否允许实现参考兼容策略；弱模式只能在隔离合成环境先取证 |
| K02 | 默认 Administrator，`-L`/`+` lookup、桥接可能强制高权限 | 当前固定 User/role 0x02；既有 ipmitool 对照 role 为 0x12。默认值、权限变化都要测试和审核 |
| K03 | 参考对部分已认证畸形 IPMI 字段更宽容 | 当前拒绝错误 responder、netfn/LUN、checksum；已有 24 项对照。决定保留保护还是按参考接受；不能把“更严格”判成一致 |
| K04 | 自动重试、命令专有超时、丢弃后继续等待、关闭请求 | 当前逐次时限、单在途、失败关闭、无重试；FRU/SEL 有总限额/整体时限。复制重试可能重复执行有状态命令；必须验证中途失败和未知执行结果 |
| K05 | raw/I2C、账户/LAN/电源/SEL/FRU/固件等可改变状态 | 仅显式 Chassis `00/02` 与 `00/04` 已获准并验证，其他写操作仍只读拒绝。能力与执行权限要区分；额外确认提示、默认拒绝或增加开关都会改变 CLI 行为，不能静默加入后宣称严格一致 |
| K06 | `-P`/环境/文件/交互密码、`-v` 报文日志、shell history | 当前不暴露凭据/报文；需要决定日志与凭据暴露兼容边界。只用合成秘密形成测试样本；真实凭据不进入报告 |
| K07 | IPv4/IPv6/DNS/地址选择、桥接、设备路径及发现探测 | 当前 Addr 单一对端并拒绝若干地址类型；需要实测参考接受/拒绝规则。禁止借兼容测试进行网络扫描 |
| K08 | 完整读取、格式/编码/OEM 解释、导出文件、动态仓库 | 当前部分 raw 保留、ASCII 子集、有界枚举、非原子读取及失败无部分输出；必须比较参考的错误/部分结果语义，不能删除差异字段 |
| K09 | 文件访问安全检查受 `--enable-file-security` 控制；默认接口、shell 和选项也受构建控制 | 必须冻结多 profile；不能更换 build flags 消除失败用例，或把宿主平台缺失当作功能不存在 |
| K10 | 程序名、版本/帮助、依赖报错、时间、随机性与潜在上游缺陷 | 提议如实标明 moonipmi 身份，协议随机字段做关系验证；这可能与字面输出全等冲突，需明确决定。内存破坏/不可复现行为记录阻塞，不复制缺陷 |

## 7. 逐项验收与完成条件 / Acceptance

矩阵每个叶用例的报告必须包含：稳定 ID、引用源码分支、两端完整提交/构建 profile、命令/输入、fixture 版本和初始状态、
权限、stdout/stderr/退出码、脱敏通信轨迹、操作前后状态、差异、时间及证据链接。
两客户端从相同且分别重置的初始状态运行；对写入、计数器、时间和事件，不允许前一个客户端污染后一个客户端的输入。
响应/故障注入由独立 fixture 定义，不能因识别客户端而调整数据。失败应保存最小复现并对照真实参考执行，不只比较自写预期。

状态使用 `NOT_IMPLEMENTED`、`PARTIAL`、`UNVERIFIED`、`BLOCKED_ENV`、`BLOCKED_DECISION`、`DIVERGENT`、`PASS`。
“参考也不支持”的具体构建组合可记录 `REFERENCE_UNAVAILABLE` 并对齐其错误，但同一功能在其他受支持组合上的要求仍存在。
没有设备的功能记阻塞，不记 PASS/N/A。一个功能组仅在所有叶用例和依赖完成后才能 PASS；代码存在、帮助列出、单次模拟通过均不足以通过整组。

全量完成须同时满足：

- 源码入口、选项、子命令分支、配置表、接口条件和配套工具均有用例映射，新增发现不得遗漏；没有未展开或未解释的条目。
- 已审核的完整平台/接口/设备矩阵均执行；没有未解决的缺失、差异、环境或决策阻塞，也没有用缩小范围代替补齐功能。
- 所有确定性可观察行为匹配；随机性、时间容差和身份显示的处理有明确审核结果，任何保留差异在声明中直说。
- 每个实际硬件结论有明确型号/固件/权限/接口证据；不能由一个 BMC 推断所有 BMC，也不将模拟测试宣传为硬件验证。
- 对认证、FFI/驱动、文件、长连接和固件路径进行针对性审查；审查通过不自动等于外部安全审计或发布许可。

审核时需要确认：1.8.19 固定基线与全构建并集；CLI/库/ipmievd/配套脚本的交付边界；K01–K10 的处理方向；
可获得的平台/设备资源。P1 及独立只读实现已获准进行，详见[进度及建议](IPMITOOL_REFERENCE.md)。除已明确授权的 Chassis `00/02` 与 `00/04` 外，其他有状态开发、真实设备操作和发布限制继续有效。

继续参考证据及独立只读功能开发；K01–K10 未裁决的实现改动保持阻塞。
不建议用删减旧接口、弱认证或 OEM 功能来降低验收范围；若坚持完全一致，这些功能和已知差异必须实际处理。
对潜在内存错误、真实秘密暴露及不可控副作用，不建议直接复制缺陷；保持阻塞并提交具体可复现事实供审核，不能暗改目标。

## 8. 固定源码依据 / Sources

- [标签对象](https://api.github.com/repos/ipmitool/ipmitool/git/tags/259e69af5d72fd57cddf8f3aa9783e4acc406dc0)与[命令注册表](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/ipmitool.c#L86)。
- [接口注册表](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/ipmi_intf.c#L58)与[平台/依赖/编译配置](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/configure.ac)。
- [CLI 分发与选项](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_main.c)、[命令手册](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/doc/ipmitool.1.in)及[OEM profiles](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_oem.c)。
- [ipmievd 实现](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/ipmievd.c)、[手册](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/doc/ipmievd.8.in)与[配套脚本](https://github.com/ipmitool/ipmitool/tree/19d78782d795d0cf4ceefe655f616210c9143e62/contrib)。
- 本库当前 [公开接口](../pkg.generated.mbti)、[范围和证据](STATUS.md)、[报文差异](COMPARISON.md)、[SDR 边界](SDR.md)和[FRU/SEL 边界](DIAGNOSTICS.md)。
