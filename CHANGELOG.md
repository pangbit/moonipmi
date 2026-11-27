# Changelog / 更新记录

## 0.2.0 (unreleased / 未发布)

<a id="sdk-020-migration"></a>

- When migrating from 0.1.0 to 0.2.0, add `GetSensorThresholds(_)` to
  exhaustive `ReadCommand` matches. On `moonc v0.10.20+65efd5b93`, a
  default native build rejects the old match with `partial_match`.
  `DeviceId` adds `provides_device_sdrs` and `additional_device_support`.
  An old complete record pattern produces a `missing_pattern_field` warning
  that becomes an error with `--deny-warn`. Include the two new fields, or
  use `..` when selecting only some fields.
- 从 0.1.0 迁移至 0.2.0 时，为 `ReadCommand` 的穷尽匹配补上
  `GetSensorThresholds(_)`。在 `moonc v0.10.20+65efd5b93` 上，默认原生构建
  就会因 `partial_match` 拒绝旧匹配。`DeviceId` 新增 `provides_device_sdrs`
  和 `additional_device_support`。旧完整解构会产生 `missing_pattern_field` 警告，
  启用 `--deny-warn` 时构建失败。完整解构应补这两个字段，只取部分字段时可用 `..`。

- Add strict DCMI capability decoding and read-only `dcmi discover` /
  `dcmi get_temp_reading` CLIs with reference selectors, output, signed
  temperatures, entity completion diagnostics and pagination. Retain bounded
  acquisition and explicit malformed-length/changing-total differences.
- 新增严格 DCMI 能力解码及只读 `dcmi discover` / `dcmi get_temp_reading` CLI，
  对齐参考选择器、输出、带符号温度、实体完成码诊断和分页；保留有界采集及明确的
  坏长度/总数变化差异。

- Add `channel authcap` CLI with reference capability text, all authentication
  masks and a completion-only single fallback from `8e02` to `0e02`. Preserve
  the SDK's single-query default, strict eight-byte responses and fail-closed
  transport errors while keeping the authenticated role unchanged.
- 新增 `channel authcap` CLI，对齐参考能力文本和全部认证掩码，并在完成码失败时仅执行一次
  `8e02` 到 `0e02` 回退。SDK 默认仍为单次查询，保留严格八字节响应和传输错误即关闭，
  认证角色不变。

- Add `session info active/all/id/handle` CLIs with reference text/CSV, valid
  count/header/LAN/Serial layouts, full uint32 IDs and reference handle low-byte
  truncation. Preserve accurate PPP ports, strict response lengths and explicit
  partial-output differences instead of copying undefined reads.
- 新增 `session info active/all/id/handle` CLI，对齐参考文本/CSV、有效计数/头部/LAN/Serial
  布局、完整 uint32 ID 和 handle 低 8 位截断。保留准确 PPP 端口、严格响应长度和部分输出差异，
  不复制未定义读取行为。

- Add `channel info` and `channel getciphers <ipmi|sol>` CLIs with reference
  text/CSV, access settings, standard/OEM pagination and first-12 display while
  retaining complete SDK results. Preserve multiple-unknown and partial-output
  differences instead of copying compiler-dependent aliases.
- 新增 `channel info` 与 `channel getciphers <ipmi|sol>` CLI，对齐参考文本/CSV、
  访问策略、标准/OEM 分页和前 12 条显示，SDK 仍保留完整结果。多未知算法别名及部分输出
  差异继续单列，不复制依赖编译器求值顺序的显示。

- Add `user summary`, `user list` and `channel getaccess` CLIs with reference
  text/CSV, both enumeration rules and matching read sequences. Support printable
  ASCII names, empty/missing names and all access fields; retain explicit
  control/non-ASCII boundaries and partial-output differences on later failures.
- 新增 `user summary`、`user list` 与 `channel getaccess` CLI，对齐参考文本/CSV、
  两种枚举规则和读取序列。支持可打印 ASCII、空/缺失名字及全部访问字段；
  控制字符/非 ASCII 保留明确边界，后续读取失败的部分输出差异单列。

- Add restricted `fru print/list <id>`, `sel info` and `sel list` CLIs with
  reference basic-ASCII FRU fields, manufacturing timestamps, SEL allocation
  metadata, threshold/Physical Security events and raw OEM layouts. Preserve
  bounded acquisition, strict malformed-input errors and explicit differences
  for short FRU reads, allocation failures and final consistency checks.
- 新增受限 `fru print/list <id>`、`sel info` 与 `sel list` CLI，对齐参考基础 ASCII
  FRU 字段、制造时间、SEL 分配信息、阈值/Physical Security 事件及原始 OEM 布局。
  保留有界采集、严格畸形输入错误，并单列短 FRU 读取、分配失败和最终一致性检查的差异。

- Add restricted `sdr info`, `sdr list [all]`, `sensor list` and `sensor reading`
  CLIs for local, unshared, linear Full/Compact sensors. Match reference info,
  analog/discrete, threshold-setting and named-reading output, validate complete
  inventories before list output, and never rebuild an empty repository. Add
  strict seven-byte threshold responses and shared linear raw conversion.
- 新增面向本地非共享线性 Full/Compact 传感器的受限 `sdr info`、`sdr list [all]`、
  `sensor list` 与 `sensor reading` CLI，对齐参考信息、模拟量/离散、阈值设置值及命名读数输出；
  清单输出前验证完整仓库，且绝不重建空仓库。新增严格七字节阈值响应及共用线性原始值换算。

- Add `chassis poh` with reference single-precision day/hour/minute formatting,
  and `chassis identify` with default, interval/off and force modes, including
  force warnings and reference help/error behavior.
- 新增 `chassis poh` 的参考单精度天/小时/分钟显示，以及 `chassis identify` 的默认、
  定时关闭和强制识别模式，包含 force 警告和参考帮助/错误行为。

- Add typed Chassis Power Control (`00/02`) and `chassis power`/`power` actions
  for on/up/off/down/cycle/reset/diag/soft/acpi. Match reference output, state,
  completion and close behavior; late responses are uncertain and never retried.
- 新增类型化 Chassis Power Control（`00/02`）及 `chassis power`/`power` 操作，
  支持 on/up/off/down/cycle/reset/diag/soft/acpi，对齐参考输出、状态、完成码和关闭行为；
  响应迟到属于结果不确定，绝不自动重试。

- Add `mc`/`bmc` `guid` and `getsysinfo` with reference encoding/text, block,
  NUL/padding and completion behavior. Keep strict SDK reads and safe length-128
  signed-`char` and length-255 boundaries. Add response-only GUID/System Info reads.
- 新增 `mc`/`bmc` 的 `guid` 与 `getsysinfo`，对齐参考编码、文本、分块、NUL/填充和完成码行为。
  严格 SDK 读取保持不变，length-128 signed-char 与 length-255 保留安全边界；新增 GUID/System Info
  response 只读入口。

- Add read-only `lan print`/`printconf` with all 21 reference fields, raw SNMP
  C-string bytes, reference partial-output/completion behavior and expected close.
  Add typed LAN channel-info and parameter-response reads for command-specific
  output policies. Unsafe short-response reads remain explicit errors.
- Correct discrete sensor state decoding when the optional high status byte is
  absent: it now defaults to zero instead of becoming `MissingStatus`.
- 新增只读 `lan print`/`printconf`，覆盖全部 21 项参考字段、原始 SNMP C 字符串字节、
  参考部分输出/完成码行为及预期关闭；新增类型化 LAN 通道信息和参数响应读取以支持命令显示策略。
  不安全的短响应读取仍明确报错。
- 修正离散传感器可选高状态字节缺失时的解码：高字节按零处理，不再误判为 `MissingStatus`。

- Add chassis capabilities/restart-cause diagnostics, bounded byte/word FRU reads
  with validated basic areas and raw unsupported fields, and bounded SEL traversal
  with standard event metadata, threshold transitions and explicit timestamp kinds.
- FRU/SEL have total limits and whole-operation timeouts, fail without partial
  results, and never perform hardware controls, FRU writes or SEL mutations.
  Add a synthetic diagnostic example and actual ipmitool 1.8.19 comparisons.
- 新增机箱能力/重启原因、校验基础区域的有界字节/字 FRU 读取，以及有界 SEL 遍历、
  标准事件元数据、阈值转换和明确时间类型。不支持字段/记录保留原始数据。
- FRU/SEL 限制总量和整体时长，失败不返回部分清单，不做硬件控制、FRU 写入或 SEL 修改。
  增加合成诊断示例及实际 ipmitool 1.8.19 对照。

- Add bounded SDR repository info/reservation/traversal and Full/Compact Sensor
  decoding, linear engineering values, units and threshold/discrete status.
  Explicitly reject unsupported routing and retain unknown record types.
- Add a loopback SDR example, 33 output comparisons with actual ipmitool 1.8.19
  `sdr list all`/`sensor list`, and nine repository boundary scenarios. No hardware
  compatibility or dynamic threshold-setting support is claimed.
- 新增有界 SDR 仓库信息/预留/遍历、Full/Compact 记录、线性工程值、单位及阈值/离散状态。
  明确拒绝不支持的路由，保留未知记录类型。
- 增加本地 SDR 示例、实际 ipmitool 1.8.19 `sdr list all`/`sensor list` 的 33 项输出对照及
  九项仓库边界场景，不宣称实机兼容或动态阈值设置支持。

- Match ipmitool 1.8.19 requester-address tolerance by default, preserving all
  other existing validation. Add 24 authenticated response-policy comparisons
  and document retained differences and risks.
- Add a pinned, loopback-only go-ipmi BMC comparison: Device ID and Chassis Status
  match ipmitool; both receive sensor completion `0xc1`. No full three-read claim.
- Add status/completion-code diagnostics without credentials or packet contents,
  an address-mismatch regression, and bilingual reproducible demo instructions.
- Reject IPv4-mapped IPv6 destinations so they cannot bypass IPv4 multicast/
  unspecified/broadcast checks; use plain IPv4 addresses instead.
- Cross-check the Python fixture with the independent ipmitool client, restricted
  to loopback, suite 17, synthetic Device ID and close.
- Add a common-fixture comparison of moonipmi/go-ipmi/ipmitool: three reads and
  two errors, plus a direct address-tolerance probe.
- Expose Device SDR/additional-support metadata, common chassis fault helpers,
  and an optional usable raw sensor reading that excludes unavailable/disabled
  scanning without confusing event-message disabling with reading failure.
- Extend the same-target comparison to 30 cases with representative status
  boundaries; use non-reserved sensor `0xfe` for the absent-sensor test.
- Keep package publication manual; no release automation or version change.

- 默认与 ipmitool 1.8.19 的请求者地址宽容行为对齐，保留其他既有校验；
  增加 24 项已认证报文策略对照，记录保留差异与风险。
- 增加固定版本、仅本机的 go-ipmi BMC 对照：设备标识和机箱状态与 ipmitool 一致，
  两者传感器均返回 `0xc1`，不宣称完整三读互通。
- 增加不含凭据或报文的状态码/完成码诊断、地址回归用例与双语复现演示说明。
- 拒绝 IPv4-mapped IPv6 对端，避免绕过 IPv4 multicast/未指定/广播限制；改用普通 IPv4 地址。
- 用独立 ipmitool 客户端交叉检查 Python 模拟器，仅限本机、套件 17、合成设备标识和关闭。
- 增加 moonipmi/go-ipmi/ipmitool 同目标三读/两错误对照及地址宽容探针。
- 补充 Device SDR/额外设备能力、常用机箱故障入口及可选传感器原始值；排除不可用和停扫，
  不把关闭事件消息误判为读数失败。
- 同目标对照扩展至 30 项代表性状态；不存在传感器用非保留编号 `0xfe`。
- 包发布保持手动；未增加自动发布，也未改变版本。

## 0.1.0 (2026-11-10)

- Initial offline IPMI LAN / RMCP+ protocol codecs and read-only command models.
- Strict checksums, response identities, bounded lengths and suite 17 handshake layouts.
- Synthetic tests, offline example and bilingual project documentation.
- Authenticated suite 17 UDP client backed by OpenSSL 3, with replay checks and fail-closed cleanup.
- Independent synthetic loopback BMC and downstream-consumer validation.
- First experimental release; no real-BMC interoperability or full-IPMI claim.

- 初步提供离线 IPMI LAN / RMCP+ 编解码与只读命令模型。
- 严格校验和、响应关联、长度边界与套件 17 握手布局。
- 合成测试、离线示例及双语项目文档。
- 基于 OpenSSL 3 的套件 17 认证 UDP 客户端、防重放与失败关闭。
- 独立合成本地 BMC 和消费方验证。
- 首次实验性发布，不宣称真实 BMC 互操作或完整 IPMI 支持。
