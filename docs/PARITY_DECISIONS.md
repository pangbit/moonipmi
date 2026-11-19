# Pending compatibility decisions / 待统一裁决的兼容事项

This register describes compatibility differences under K01–K10. The current
implementation keeps its large-count precision. The read-only LAN and MC CLI
retains the role, length, diagnostic and cleanup differences below.
[Full-parity plan](IPMITOOL_PARITY_PLAN.en.md), [read-only CLI](CLI.md).

本页记录 K01–K10 中的兼容差异。当前实现保留大计数精度。LAN 与 MC 只读 CLI 仍有下列权限、
长度、诊断和清理差异。[完整对齐计划](IPMITOOL_PARITY_PLAN.md)、[只读 CLI](CLI.md)。

| Decision / 事项 | Observed impact / 已观察影响 | Recommendation and status / 建议及状态 |
|---|---|---|
| K06/K08/K10 complete LAN print text / LAN print 完整文本 | Reference prints SNMP community bytes through C `%s`, uses a reported cipher count to select IDs, and retains partial text before later errors / 参考用 C `%s` 输出 SNMP community，按报告计数显示套件 ID，后续失败仍保留前面文本 | **Match the reference for defined behavior, as instructed.** The CLI now emits community bytes through the first NUL, counted IDs, special layout text and partial output with matching completion/close behavior. Unsafe short-response reads remain explicit errors / **按指示对齐已定义行为**。CLI 现保留首个 NUL 前的 community 字节、计数 ID、特殊布局文本及部分输出和完成/关闭行为；不安全短响应读取仍明确报错。[42 executions / 22 leaves / 42 次执行、22 叶项](CLI.md) |
| K10 POH precision / 通电精度 | Reference float display loses a minute at count 16,777,217; API is exact / 参考单精度显示少一分钟，API 精确 | **Preserve exact API: instructed; match reference rounding in the CLI** / **按指示保留 API 精确值，CLI 对齐参考舍入**. [Evidence / 证据](MANAGEMENT.md), [aux checker / 辅助检查](CLI.md) |
| K10 GUID time / GUID 时间 | Reference uint32/SEL formatter wraps or shows relative time; API retains signed seconds / 参考时间回绕或显示为相对时间 | **Match the reference in the CLI, as instructed.** Preserve signed seconds in the API; the CLI applies uint32/SEL formatting including `Unspecified`, with UTC and non-UTC comparisons / **按指示对齐 CLI**。API 保留有符号秒，CLI 使用 uint32/SEL 格式并覆盖 `Unspecified`、UTC 和非 UTC 时区.[Evidence / 证据](IDENTITY.md) |
| K08 System Info strings / 系统信息字符串 | Signed-char long-length behavior, NUL truncation, extra padding and encoding-specific request counts differ / 长度符号性、零字节截断、填充及编码请求数不同 | **Match reference CLI block/text behavior for defined cases.** Keep strict SDK reads; record signed-`char` length 128 separately and keep length 255 as a safe boundary without reproducing overflow / **对齐已定义的 CLI 分块与文本行为**。SDK 保持严格读取；length 128 的 signed-char 差异单列，length 255 保留安全边界，不复制溢出.[Evidence / 证据](IDENTITY.md) |
| K08/K10 partial failures / 部分失败 | System Info errors can exit 0 with partial text; channel-info later errors retain prior sections and exit nonzero; malformed cipher records print a prefix and exit 0; user/session scans retain earlier rows on failure / 各类命令的部分输出及退出行为不同，用户/会话扫描失败保留前面记录 | Keep typed failures explicit in the SDK. The System Info CLI now matches positive-completion partial text, stderr and exit zero; other command families remain to be reviewed / SDK 保持明确错误；System Info CLI 已对齐正完成码的部分文本、stderr 和零退出，其他命令族继续审核.[Identity](IDENTITY.md), [channel](CHANNEL.md), [users](USERS.md), [sessions](SESSIONS.md) |
| K03/K04/K10 session decoding and selectors / 会话解码与选择器 | Reference PPP port reads the LAN union offset; malformed-length records are padded/truncated or reuse prior fields; uint32 handles truncate to bytes / 参考 PPP 端口取 LAN 偏移，坏长度补零/截断或沿用先前字段，uint32 句柄截成一字节 | Preserve the wire serial port, complete layouts and byte-sized handles; decide CLI emulation separately / 建议保留报文中的串口端口、完整布局及字节范围句柄，CLI 模拟待统一裁决. [43 differences plus one observation / 43 项差异及一项观察](SESSIONS.md) |
| K06/K08 username rendering / 用户名显示 | Reference prints name bytes directly, including commas/quotes/newlines in CSV; three observed cases / 参考直接打印名字字节，CSV 中的逗号/引号/换行也不转义，已有三项观察 | Preserve raw bytes and distinguish missing versus empty names; CLI quoting/logging policy pending / 保留原始字节及缺失/空名字区别，CLI 引用与日志规则待定. [Evidence / 证据](USERS.md) |
| K10 cipher printing / 套件列表显示 | Measured reference prints at most 12 records; multiple unknown labels can alias depending on compiler / 参考最多显示 12 条，多个未知标签可能随编译器出现别名 | Preserve all records and distinct algorithm IDs; do not silently copy truncation or claim equality / 建议保留完整列表与各算法 ID，不静默复现截断或宣称一致；待裁决. [Evidence / 证据](CHANNEL.md) |
| K01/K02 authentication and privilege / 认证与权限 | Suite 17/nonempty credentials/User/role 02 differ from reference options/defaults and role 12 / 与参考认证范围、默认权限和 lookup 位不同 | Keep current defaults while weak/legacy modes and privilege policy await explicit review / 保持当前默认值，弱/旧认证及权限策略待明确审核. [Plan / 计划](IPMITOOL_PARITY_PLAN.md) |
| K04 capability-query fallback / 能力查询回退 | Reference retries without the extended-data bit after a failed query, even on permission denial; API returns the first failure. Both stay suite17/User / 参考首次失败（含权限拒绝）后清除扩展位重查，API 返回首次错误，双方仍为 suite17/User | Keep the single-query default; consider an explicit same-session option with at most one fallback and preserved first completion code; future CLI behavior pending / 建议保留单次查询默认值，后续考虑显式选项：同一会话最多回退查询一次并保留首次完成码；未来 CLI 行为待定. [Six cases / 六项证据](NETWORK_STATUS.md) |
| K03/K10 network response lengths / 网络响应长度 | Authcap/statistics reference ignores extra bytes and prints values for incomplete data; bytes outside supplied responses are not assumed stable / 参考能力/统计查询忽略多余字节，短响应仍打印，未返回字节的取值不假定稳定 | Keep complete-layout checks and raw values; do not emulate unspecified tail reads / 建议保留完整布局校验与原始值，不模拟未指定尾部取值，兼容规则待裁决. [Evidence / 证据](NETWORK_STATUS.md) |
| K04/K06/K08 LAN print scope and failures / LAN print 范围与失败 | Selected IPv4 scope still differs; the 21-parameter acquisition API preserves raw fields. Reference failure points, partial output, secret bytes and special layouts now have direct CLI comparisons; unsafe short tails remain distinct / IPv4 选定 API 范围不同，21 项采集保留原始字段；参考失败点、部分输出、秘密字节和特殊布局已有直接 CLI 对照，不安全短尾部仍不同 | Match reference completion, partial-output and display behavior for defined cases. Keep bounded acquisition and safe errors for missing required bytes instead of copying out-of-bounds reads / 已定义场景对齐完成码、部分输出和显示行为；保留有界采集及必需字节缺失的安全错误，不复制越界读取。[CLI](CLI.md), [acquisition / 采集](LAN_CONFIGURATION.md) |
| K03 packet validation / 报文校验 | Authenticated responder/netfn/LUN/checksum acceptance differs / 已认证报文的相关字段接受行为不同 | Retain current checks pending decision; stricter is not equivalent / 待裁决前保留检查，更严格不等于一致. [24-case evidence / 24 项证据](COMPARISON.md) |
| K04/K08 bounds and cleanup / 边界与清理 | No retries, whole-operation bounds, strict record/metadata failures and local abort differ / 无重试、整体限制、严格校验及本地中止有差异 | Preserve bounded reads now; review retry, partial-result and cleanup contracts together / 当前保留有界读取，重试、部分结果和清理合同统一审核 |
| K05/K06 controls and secrets / 控制与秘密 | Only explicit Chassis `00/02` and `00/04` are implemented as state-changing commands; other writes and most reference credential/logging paths remain absent / 仅显式 Chassis `00/02` 与 `00/04` 作为有状态命令实现，其他写操作及多数参考凭据/日志路径仍未实现 | Power control and identify require separate synthetic authorization; no real-device operation, privilege elevation, generic raw or other writes. Keep `-E` environment credentials only; no argv/file/prompt secrets or packet logs / 电源控制与识别仅在合成环境获授权验证；不操作实机、不提权、不提供通用 raw 或其他写入；继续仅用 `-E`，不扩展其他凭据或报文日志 |
| K07/K09 environments / 环境 | Single-peer native transport and one four-interface reference profile do not cover all platforms/builds / 单对端传输与首个四接口 profile 不覆盖全平台/构建 | Keep missing transports, profiles and hardware visible; never replace missing evidence with PASS / 缺失接口、构建和硬件继续明确标记，不以通过替代证据 |

The [LAN policy SDK](LAN_POLICY.md) remains independent of SNMP reads. The
[read-only LAN print CLI](CLI.md) now resolves its defined SNMP/plaintext,
counted-layout, partial-output and completion behavior by following the reference;
only unsafe/unspecified short-response behavior remains deliberately different.

[LAN 策略 SDK](LAN_POLICY.md)继续独立于 SNMP 读取；[只读 LAN print CLI](CLI.md)已按参考确定
SNMP 明文、计数布局、部分输出及完成行为，仅不安全/未定义短响应行为保留有意差异。

The recommendations above are proposals. Keep unresolved differences in the
acceptance matrix when assessing full equivalence.

以上为建议。评估完整一致性时，应在验收矩阵中保留尚未解决的差异。
