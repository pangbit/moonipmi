# Scope and evidence / 范围与证据

Use the [current offline verification index](READ_ONLY_VERIFICATION.md) to
reproduce current checkout behavior. The comparison runs and CI coverage
below describe their original commits.

当前源码可从[离线复现索引](READ_ONLY_VERIFICATION.md)核对。下文的历史对照及 CI 覆盖只对应各自提交。

## Implemented / 已实现

Suite 17 RAKP authentication, protected RMCP+ packets, replay/identity validation,
connected UDP transport, per-exchange deadlines, single-flight requests, User
privilege and close/abort. Three typed read-only commands: Device ID, Chassis
Status and raw Sensor Reading, plus SDR repository traversal and Full/Compact
sensor interpretation. Protocol/session logic is MoonBit; cryptographic
primitives are supplied by OpenSSL 3 through a small C adapter.

已实现套件 17 RAKP 认证、受保护 RMCP+ 报文、防重放/身份校验、连接式 UDP、逐次超时、
单在途请求、User 权限及关闭/中止。提供设备标识、机箱状态、传感器原始值三项类型化只读命令，以及 SDR 仓库遍历和 Full/Compact 解释。
MoonBit 负责协议和会话，薄 C 适配调用 OpenSSL 3 密码学原语。

## Read-only diagnostics / 只读诊断

Current unreleased source also provides chassis capabilities/restart cause,
validated basic FRU inventory (byte/word access), and bounded SEL enumeration with
raw OEM retention and standard event metadata. FRU/SEL enforce total size/count
and overall deadlines. The original stage passed 41 native test groups and its
focused checker. The direct CLI now adds `fru print/list <id>`, `sel info` and
`sel list`, including read-only allocation metadata. Its checker passed **88
executions / 53 leaves** on local macOS and Linux and runs on both CI platforms:
33 complete output/exit matches, two acquisition differences, 11 no-partial-output
faults and seven safe local boundaries. See [scope and reproduction](DIAGNOSTICS.md).
Exact-commit CI is separate evidence; no real BMC validation or publication is claimed.

当前未发布源码新增机箱能力/重启原因、经校验的基础 FRU（字节/字访问）和有界 SEL 枚举，
保留 OEM 原始记录，解析标准事件元数据。FRU/SEL 限制总量及整体时长；原阶段通过 41 组原生测试及聚焦检查。
直接 CLI 新增 `fru print/list <id>`、`sel info` 与 `sel list`，包含只读分配信息。
检查器在本地 macOS/Linux 均通过 **88 次执行、53 个叶项**，并接入双平台 CI：33 项完整输出/退出对照、
两项采集差异、11 项故障无部分输出及七项本地安全边界。范围及复现见 [诊断文档](DIAGNOSTICS.md)。
确切提交的 CI 是独立证据，不宣称实机验证或已发布。

## Management reads / 管理状态读取

The current source also implements `self_test`, `global_enables`, `watchdog_timer`
and `power_on_hours`. That batch passed 46 native test groups. The new checker
records 56 output projections, eight completion-error projections, 11 moon-only
length boundaries and one POH display-precision difference across 127 executions.
See [API semantics and evidence](MANAGEMENT.md). These actual read-only APIs do
not add a compatible CLI, controls or real-device evidence.

当前源码还实现四个管理状态读取 API；该批次通过 46 组原生测试。新检查在 127 次执行中记录
56 项输出映射、8 项完成码错误映射、11 项仅 moonipmi 的长度边界及 1 项通电计数显示精度差异。
语义与证据见 [管理状态读取](MANAGEMENT.md)；尚无兼容 CLI、控制功能或实机证据。

## GUID and System Info reads / GUID 与系统信息读取

The identity APIs cover `device_guid` and six named System Info strings. Their
SDK comparison retains 180 executions / 94 leaves. The new `mc/bmc guid` and
`mc/bmc getsysinfo` CLI adds 197 executions / 99 leaves per platform: 97 complete
matches, one signed-`char` length-128 difference and one safe length-255 boundary.
See [identity API semantics and evidence](IDENTITY.md). Authentication defaults
and exact POH values are unchanged; no full-family parity or hardware evidence
is claimed.

身份 API 覆盖 GUID 与六项系统信息字符串，SDK 对照保留 180 次执行、94 个叶项；新增
`mc/bmc guid` 与 `mc/bmc getsysinfo` CLI 每平台执行 197 次、形成 99 个叶项：97 项完整一致、
1 项 signed-char length-128 差异和 1 项 length-255 安全边界。详见[身份信息 API 与证据](IDENTITY.md)。
认证默认值及通电计数精度不变，不宣称完整功能族或实机一致。

## Channel reads / 通道读取

Current source adds `channel_info`, `channel_access` for volatile/nonvolatile
policy and `channel_cipher_suites` for IPMI/SOL advertisements. That batch
passed 55 native test groups. [178 executions / 108 leaves](CHANNEL.md) record 61
output, 2 raw, 9 rejection, 10 moon-only boundaries and 26 divergent outcomes.
Reference list truncation, unknown-label aliasing and partial outputs remain
open in the [decision register](PARITY_DECISIONS.md). No authentication, privilege,
cipher selection, SOL activation or real-device controls were added or changed.

当前新增通道信息、活动/持久通道策略和 IPMI/SOL 套件声明读取；该批次原生测试共 55 组。
[178 次执行、108 个叶项](CHANNEL.md)包含 61 项输出映射、2 项 raw、9 项拒绝、10 项本库边界
和 26 项差异。参考列表截断、未知标签别名与部分输出继续列入[裁决汇总](PARITY_DECISIONS.md)。
未新增或改变认证、权限、套件选择、SOL 激活或真实设备控制。

## User reads / 用户读取

Current source adds `user_access`, `user_name`, `user_record` and `users`, including
both reference enumeration rules and explicit name-completion-0xcc handling.
That batch passed 58 native test groups. [174 actual-client executions / 104 leaves](USERS.md)
record 57 output, 5 raw, 12 rejection, 15 moon-only boundaries, 12 partial-output
differences and 3 unescaped-name observations. Reports retain exact output bytes,
including binary names. The [decision register](PARITY_DECISIONS.md) keeps these
unresolved alongside GUID, precision, safety and earlier partial-output differences.
No account writes, password tests, privilege changes or real-device controls were added.

当前新增用户权限、名字、单用户记录及列表读取，包含两种参考枚举规则和名字完成码 0xcc 的明确处理。
该批次原生测试共 58 组；[174 次实际客户端执行、104 个叶项](USERS.md)记录 57 项输出映射、5 项 raw、
12 项拒绝、15 项本库边界、12 项部分输出差异和 3 项未转义名字观察。报告保留含二进制名字在内的
精确输出字节；上述未决事项与 GUID、精度、安全及既有部分输出差异一起纳入[裁决汇总](PARITY_DECISIONS.md)。
未新增账户写入、密码测试、权限变更或真实设备控制。

## Session information reads / 会话信息读取

Current source adds `session_info` with current/ID/handle/slot selectors and
bounded `sessions` enumeration. That batch passed 61 native test groups.
[283 executions / 186 leaves](SESSIONS.md) record 116 output, 2 raw, 12 rejection,
12 moon-only boundaries, 43 differences and one reference-only observation.
PPP port offsets, accepted malformed lengths, partial output and handle truncation
remain open in the [decision register](PARITY_DECISIONS.md). No remote session
controls, authentication changes or real-device evidence are introduced.

当前新增四种选择器的会话信息查询及有界枚举，该批次原生测试共 61 组。
[283 次执行、186 个叶项](SESSIONS.md)包含 116 项输出、2 项 raw、12 项拒绝、12 项本库边界、
43 项差异及一项参考单侧观察。PPP 端口偏移、坏长度接受、部分输出和句柄截断继续列入
[裁决汇总](PARITY_DECISIONS.md)，未新增远端会话控制、认证变更或实机证据。

## Network status reads / 网络状态读取

Current source adds `channel_auth_capabilities` and non-clearing `lan_statistics`.
That batch passed 64 native test groups. [291 executions / 158 leaves](NETWORK_STATUS.md)
record 105 output, 6 raw, 18 rejection, 17 moon-only boundaries, 8 differences and
4 short-response observations. Query fallback and response-length tolerance stay
open in the [decision register](PARITY_DECISIONS.md). The query's version/privilege
parameters do not alter the existing suite-17/User session. The later acquisition
API below covers all print parameter blocks; full interpretation, automatic
discovery, controls, compatible CLI and real-device semantics remain absent.

当前新增通道认证能力查询及不清零的 LAN 统计，该批次原生测试共 64 组。
[291 次执行、158 个叶项](NETWORK_STATUS.md)包含 105 项输出、6 项 raw、18 项拒绝、17 项本库
边界、8 项差异及 4 项短响应观察。查询回退和长度接受继续列入[裁决汇总](PARITY_DECISIONS.md)。
查询的版本/权限参数不改变既有 suite 17/User 会话；下述后续采集 API 已覆盖全部 print 参数块，
完整解释、自动发现、控制、兼容 CLI 及实机语义仍缺失。

## Selected LAN IPv4 reads / 选定 LAN IPv4 读取

The selected LAN IPv4 API provides ten individual parameter reads and a
bounded combined read for addresses, gateways and VLANs. It retains request
revisions, raw bytes and optional field errors. [Selected IPv4 scope](LAN_IPV4.md).

选定 IPv4 API 提供十项独立读取及有界组合读取，覆盖地址、网关和 VLAN，并保留响应修订、
原始字节和可选字段错误。[选定 IPv4 范围](LAN_IPV4.md)。

## LAN acquisition and field corrections / LAN 采集与字段修正

The library acquires all 21 reference print parameter blocks and discovers the
first supported LAN channel. Typed reads cover alert destinations, cipher and
lockout policy, IPv4 headers and ARP. The read-only CLI now implements reference
`lan print`/`printconf` text and defined failure behavior, with safe short-data errors.
[Acquisition](LAN_CONFIGURATION.md), [discovery](LAN_DISCOVERY.md),
[alerts](LAN_ALERTS.md), [policy](LAN_POLICY.md), [headers and ARP](LAN_IPV4_HEADER_ARP.md).

The diagnostic field checker covers unknown SEL versions and standard or OEM
records. The read-only CLI supports selected LAN, management, chassis and boot
queries. Device ID product names and IANA registry lookup have dedicated
coverage. [Diagnostics](DIAGNOSTICS.md), [CLI scope](CLI.md), [IANA names](IANA_NAMES.md).

库支持参考 print 的 21 项参数采集和首个受支持的 LAN 通道发现，并提供告警目的地、套件与锁定策略、
IPv4 头部与 ARP 的类型化读取。只读 CLI 已实现参考 `lan print`/`printconf` 文本及已定义失败行为，
短数据仍采用安全错误。
[采集](LAN_CONFIGURATION.md)、[发现](LAN_DISCOVERY.md)、[告警](LAN_ALERTS.md)、
[策略](LAN_POLICY.md)、[头部与 ARP](LAN_IPV4_HEADER_ARP.md)。

诊断字段检查器覆盖未知 SEL 版本及标准或 OEM 记录。只读 CLI 支持选定的 LAN、管理、机箱和
启动查询。Device ID 产品名和 IANA 注册表查找有独立的测试范围。
[诊断](DIAGNOSTICS.md)、[CLI 范围](CLI.md)、[IANA 名称](IANA_NAMES.md)。

## Full-parity work / 完整对齐工作

P1 defines an unpatched reference build and per-platform evidence. Full command
family parity, hardware behavior and platform profiles remain open. The existing
authentication and packet-validation policy is documented in the decision register.
[Reference build](IPMITOOL_REFERENCE.md), [acceptance matrix](IPMITOOL_PARITY_MATRIX.en.md),
[decisions](PARITY_DECISIONS.md).

P1 定义固定无补丁参考构建和各平台证据。完整命令族兼容性、实机行为及平台 profile 仍待验收。
现有认证与报文校验策略详见裁决汇总。[参考构建](IPMITOOL_REFERENCE.md)、
[验收矩阵](IPMITOOL_PARITY_MATRIX.md)、[裁决](PARITY_DECISIONS.md)。

## Earlier verified evidence / 早期已验证证据

- 24 native test groups on macOS: codecs, malformed inputs, RAKP/KDF, protected
  packet tampering/truncation/replay, all AES padding residues, deadlines and cleanup.
- RFC 4231 HMAC-SHA256 and NIST SP 800-38A raw AES-CBC vectors.
- Independent Python HMAC/OpenSSL-generated synthetic RAKP/KDF/packet vectors.
- An independent loopback Python BMC validates the full handshake, three reads,
  and graceful close. The in-process MoonBit mock additionally covers failure paths.
- Default native check/test/build, offline example, and a separate downstream
  workspace consumer built without custom link flags and passed the Python exchange.
- ipmitool 1.8.19 independently cross-checked the Python fixture: suite 17,
  synthetic Device ID and graceful close. This validates the fixture, not real hardware.
- Focused read-only review of authentication, FFI lengths and error cleanup.

macOS 已验证：24 组 native 测试；RFC/NIST 密码学向量；Python 独立生成的合成会话/报文向量；
独立 Python 本地 BMC 全握手、三项读取、关闭会话；MoonBit 内置模拟器验证失败路径；
默认检查/测试/构建、离线示例及无需自定义链接参数的独立消费方构建与交互。
ipmitool 1.8.19 已独立交叉验证 Python 模拟器的套件 17、合成设备标识及关闭；不是硬件验证。
已完成一次认证、FFI 长度及错误清理的聚焦只读审查，不等于安全审计。

The expanded baseline at `92301fd` passed both Linux and macOS CI:
[verified run](https://github.com/pangbit/moonipmi/actions/runs/42864609585).
Both jobs passed the 23 native tests, check/build, offline example and complete
MoonBit/Python loopback exchange. The 30-case three-client matrix and both
response-address probes passed in the **Linux job**; those optional steps are
skipped in macOS CI and have separate local macOS evidence above. This is evidence
for that exact revision, not a claim about untested future commits.

扩展基线 `92301fd` 已通过上述 Linux/macOS CI。两个任务均通过 23 组 native 测试、
检查/构建、离线示例及 MoonBit/Python 完整本地交互。30 项三客户端矩阵与两个响应地址探针
在 **Linux 任务**中通过；macOS CI 跳过这些可选步骤，其本地 macOS 证据见上。
该结果对应这一确切版本，不替代后续提交的验证。

## Session information / 会话信息

The direct CLI now supports `session info active/all/id/handle`. Its checker
passed **360 executions / 180 leaves** on local macOS and Linux and runs on both
CI platforms: 126 complete stdout/stderr/exit/read-sequence matches, six PPP port
differences, ten partial-output differences, 26 response-length differences and
12 rejection cases. Valid count/header/LAN/Serial layouts and handle low-byte
truncation match the reference. Accurate PPP ports, strict lengths and no partial
MoonBit output are preserved. See [scope and evidence](SESSIONS.md).

直接 CLI 现已支持 `session info active/all/id/handle`。检查器在本地 macOS/Linux 均通过
**360 次执行、180 个叶项**，并接入双平台 CI：126 项完整输出/退出/读取序列对照、
六项 PPP 端口差异、十项部分输出差异、26 项响应长度差异和 12 项拒绝场景。
有效计数/头部/LAN/Serial 布局和 handle 低 8 位截断与参考一致；PPP 端口保持准确、响应长度严格校验，
本库不输出部分结果。范围及证据见 [SESSIONS](SESSIONS.md)。

## Authentication capabilities / 认证能力

The direct CLI now supports `channel authcap`. Its checker passed **200
executions / 100 leaves** on local macOS and Linux and runs on both CI platforms:
94 complete stdout/stderr/exit/read-sequence matches, three fallback-failure
rejections, one extra-response difference and two short-response observations.
The CLI matches the reference's completion-only fallback from `8e02` to `0e02`,
while the SDK keeps its single-query default. Strict eight-byte responses and
the authenticated role remain unchanged. See [scope and evidence](NETWORK_STATUS.md).

直接 CLI 现已支持 `channel authcap`。检查器在本地 macOS/Linux 均通过 **200 次执行、100 个叶项**，
并接入双平台 CI：94 项完整输出/退出/读取序列对照、三项回退失败拒绝、一项额外响应差异和两项短响应观察。
CLI 对齐参考完成码触发的一次 `8e02` 到 `0e02` 回退，SDK 默认仍为单次查询。
严格八字节响应和认证角色保持不变。范围及证据见 [NETWORK_STATUS](NETWORK_STATUS.md)。

## Channel info and cipher lists / 通道信息与套件列表

The direct CLI now supports `channel info` and `channel getciphers <ipmi|sol>`.
Its checker passed **198 executions / 99 leaves** on local macOS and Linux and
runs on both CI platforms: 77 complete stdout/stderr/exit/read-sequence matches,
four partial-output differences, four partial-parse differences, four multiple-
unknown display differences and ten rejection cases. The CLI matches the
reference's first-12 display limit while the SDK retains all records. Multiple
unknown IDs, malformed prefixes and access-failure partial output remain
separate differences. See [scope and evidence](CHANNEL.md).

直接 CLI 现已支持 `channel info` 与 `channel getciphers <ipmi|sol>`。
检查器在本地 macOS/Linux 均通过 **198 次执行、99 个叶项**，并接入双平台 CI：
77 项完整输出/退出/读取序列对照、四项部分输出差异、四项部分解析差异、四项多未知算法显示差异及
十项拒绝场景。CLI 对齐参考前 12 条显示上限，SDK 保留全部记录。多未知编号、畸形前缀和
access 失败部分输出继续单列。范围及证据见 [CHANNEL](CHANNEL.md)。

## User and access reads / 用户与访问读取

The direct CLI now supports `user summary`, `user list` and `channel getaccess`
using the existing typed access/name reads and both enumeration rules. Its checker
passed **130 executions / 67 leaves** on local macOS and Linux and runs on both CI
platforms: 55 complete stdout/stderr/exit/read-sequence matches, four partial-output
differences, four rejection cases and four safe local name boundaries. Printable
ASCII names, including spaces, commas and quotes, match the reference; control
and non-ASCII names fail before output. Later access/name failures produce no
partial MoonBit output, unlike the reference prefix. See [scope and evidence](USERS.md).

直接 CLI 现已支持 `user summary`、`user list` 与 `channel getaccess`，复用类型化权限/名字读取和
两种枚举规则。检查器在本地 macOS/Linux 均通过 **130 次执行、67 个叶项**，并接入双平台 CI：
55 项完整输出/退出/读取序列对照、四项部分输出差异、四项拒绝及四项本地名字安全边界。
含空格、逗号和引号的可打印 ASCII 名字与参考一致；控制字符和非 ASCII 在输出前失败。
后续 access/name 失败时本库不输出部分结果，与参考前缀不同。范围及证据见 [USERS](USERS.md)。

## SDR subset / SDR 子集

The original SDR stage passed 32 native test groups on local macOS, 33 output comparisons
across moonipmi and actual ipmitool 1.8.19 `sdr list all`/`sensor list`, and nine
repository boundary scenarios. The original example comparison remains Linux-only
in CI. The restricted direct CLI now supports `sdr info`, `sdr list [all]`,
`sensor list` and named `sensor reading` for local unshared linear Full/Compact
sensors, including read-only threshold settings. Its checker passed **85
executions / 52 leaves** on both local macOS and Linux, and runs on both CI
platforms: 33 stdout/stderr/exit/read-sequence matches, two no-rebuild empty
cases, nine no-partial-output faults and eight safe local boundaries. The
[SDR listing acceptance table](SDR.md#sdr-listing-acceptance--sdr-清单验收) covers the later
Full, Compact and Event-Only listings, unit display and observed differences.
These local results do not substitute for CI
on a specific commit.

原 SDR 阶段在本地 macOS 通过 32 组 native 测试、moonipmi 与实际 ipmitool 1.8.19
`sdr list all`/`sensor list` 的 33 项输出对照及九项仓库边界场景；原示例对照在 CI 中仍仅由 Linux 执行。
受限直接 CLI 现已支持本地非共享线性 Full/Compact 传感器的 `sdr info`、`sdr list [all]`、
`sensor list` 与命名 `sensor reading`，并只读获取阈值设置值。检查器在本地 macOS/Linux 均通过
**85 次执行、52 个叶项**，并接入双平台 CI：33 项输出/退出/读取序列对照、两项空仓库不重建、
九项故障无部分输出及八项本地安全边界。后续 Full、Compact、Event-Only 清单、单位显示和实测差异见
[SDR 清单验收表](SDR.md#sdr-listing-acceptance--sdr-清单验收)。
本地结果不替代确切提交的 CI 证据。

## DCMI capability and temperature reads / DCMI 能力与温度读取

The direct CLI now supports `dcmi discover` and `dcmi get_temp_reading`. Its
checker passed **34 executions / 17 leaves** on local macOS and Linux and runs
on both CI platforms: nine complete stdout/stderr/exit/read-sequence matches,
four partial-output differences and four response-length differences. Capability
selectors 1–4, signed inlet/CPU/baseboard temperatures, completion-only entity
skips and reference pagination match for defined cases. Strict layouts and
changing-total checks remain explicit. See [scope and evidence](DCMI.md).

直接 CLI 现已支持 `dcmi discover` 与 `dcmi get_temp_reading`。检查器在本地 macOS/Linux
均通过 **34 次执行、17 个叶项**，并接入双平台 CI：九项完整 stdout/stderr/退出/读取序列对照、
四项部分输出差异和四项响应长度差异。能力选择器 1–4、带符号 inlet/CPU/baseboard 温度、
完成码跳过实体及参考分页在已定义场景一致，严格布局和总数变化校验继续单列。
范围及证据见 [DCMI](DCMI.md)。

## Not verified / 尚未验证

No real hardware BMC, production network, platform certification, exhaustive IPMI
conformance or external security audit. Full three-read interoperability with the
pinned go-ipmi BMC has not passed because it does not implement Get Sensor Reading.

未验证真实 BMC、生产网络、平台认证、完整规范一致性或外部安全审计。
固定 go-ipmi BMC 未实现 Get Sensor Reading，尚未通过完整三读互操作。

## Requester compatibility and reference limit / 请求者兼容与对照限制

The current unreleased source tolerates the response requester byte like ipmitool
1.8.19 while preserving all other existing checks. Local macOS verification passed
24 native test groups, the 24-case response-policy comparison and the existing
30-case three-client matrix. See [exact policy, retained differences and risks](COMPARISON.md).
These current local results do not replace CI evidence for a specific commit.

At go-ipmi commit `d4fb9c6923cb22f7e3c982590e57f1f2c3b58ce6`, responses hardcode
requester `0x20`, rather than echoing `0x81`. moonipmi and ipmitool now both return
matching Device ID and Chassis Status from this unmodified BMC; both receive sensor
completion `0xc1`. The former requester rejection had hidden this separate command
limit. Python remains the independent three-read target. See [demo instructions](DEMO.md).
Mooncakes 0.1.0 remains unchanged and still rejects the requester mismatch.

当前未发布源码与 ipmitool 1.8.19 一样容忍响应请求者字节，保留其他既有检查。
macOS 本地已通过 24 组 native 测试、24 项报文策略对照和既有 30 项三客户端矩阵。
具体策略、保留差异和风险见对照文档；当前本地结果不替代确切提交的 CI 证据。
固定 go-ipmi 服务端将请求者硬编码为 `0x20`，未回显 `0x81`。两客户端现均能读取一致的
设备标识和机箱状态，传感器均收到 `0xc1`。旧地址拒绝曾遮住此独立命令限制。
独立三读目标仍是 Python 模拟器。Mooncakes 0.1.0 未变，仍拒绝请求者地址不匹配。

## Common-target client comparison / 同目标客户端对照

The three clients (moonipmi, pinned go-ipmi, ipmitool 1.8.19) passed 30 cases on
one independent Python fixture: three read-only results, representative status boundaries and two error classes.
See [comparison scope, normalized fields, differences and reproduction](COMPARISON.md).
The separate response-policy comparison records requester tolerance and retained
strict checks. Neither comparison proves hardware compatibility.

三客户端在同一独立 Python 模拟器上通过 30 项：三项只读结果、代表性状态边界和两类错误。
范围、归一化字段、差异及复现见对照说明；独立报文策略对照记录请求者宽容和保留的严格检查。
这些对照均不表示硬件兼容已验证。

## Release gate / 发布门槛

Pass the Linux/macOS CI, inspect package contents and privacy/secret checks,
confirm native downstream-consumer support and registry requirements.
Describe the release as an experimental, primarily read-oriented subset with
explicit Chassis power control and identify. Hardware access, if needed later,
requires a separately authorised target and account.

发布前需要 Linux/macOS CI、打包内容与敏感信息检查、原生消费方兼容性验证，以及包仓库要求确认。
发布描述应准确写明以只读为主、含显式机箱电源控制与识别的实验性子集。后续真实硬件验证必须另有明确授权的目标与账号。

## Current exclusions / 当前不含

Outside the documented Chassis Power Control and Identify commands, there are
no hardware-configuration writes. No anonymous access, downgrade fallback,
IPMI 1.5, Kg override, general OEM protocols, SOL activation/stream, automatic
reconnect, OEM sensor conversion, Device SDR discovery/traversal, bridging,
shared Compact expansion or network scanning. The [current read-only index](READ_ONLY_VERIFICATION.md)
lists the selected Device SDR, SOL metadata and explicit sensor conversion
paths separately. An application may explicitly reconnect.
The module uses the toolchain's documented experimental native build-config API;
that API and its pinned toolchain compatibility are maintenance considerations.

除已记录的 Chassis Power Control 与 Identify 之外，不写硬件配置。不含匿名、降级、IPMI 1.5、
Kg 覆盖、通用 OEM 协议、SOL 激活/数据流、自动重连、OEM 传感器换算、Device SDR 发现/遍历、
桥接、共享 Compact 展开或网络扫描。[当前复现索引](READ_ONLY_VERIFICATION.md)另列有限的
Device SDR、SOL 元数据及显式传感器换算。应用可以明确重新连接。使用官方文档中的实验性原生构建配置 API，
维护时需要关注其变化和固定工具链兼容性。
