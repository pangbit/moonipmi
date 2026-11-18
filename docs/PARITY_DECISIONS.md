# Pending compatibility decisions / 待统一裁决的兼容事项

This register describes compatibility differences under K01–K10. The current
implementation keeps its large-count precision. The read-only LAN and MC CLI
retains the role, length, diagnostic and cleanup differences below.
[Full-parity plan](IPMITOOL_PARITY_PLAN.en.md), [read-only CLI](CLI.md).

本页记录 K01–K10 中的兼容差异。当前实现保留大计数精度。LAN 与 MC 只读 CLI 仍有下列权限、
长度、诊断和清理差异。[完整对齐计划](IPMITOOL_PARITY_PLAN.md)、[只读 CLI](CLI.md)。

| Decision / 事项 | Observed impact / 已观察影响 | Recommendation and status / 建议及状态 |
|---|---|---|
| K06/K08/K10 complete LAN print text / LAN print 完整文本 | Reference prints SNMP community bytes through C `%s`, uses a reported cipher count to select IDs, and retains partial text before later errors / 参考用 C `%s` 输出 SNMP community，按报告计数显示套件 ID，后续失败仍保留前面文本 | Keep the 21 raw fields; decide whether the CLI may display community bytes and how to handle non-NUL text/incomplete counted data before adding complete `lan print`. Do not silently redact/omit fields and claim full output / 建议保留 21 项 raw，先裁定 CLI 是否明文输出 community 及非 NUL 文本/计数数据不完整的规则，再接入完整 print；不静默脱敏/省略字段后宣称完整。Pending / 待裁决. [CLI scope / CLI 范围](CLI.md), [acquisition / 采集](LAN_CONFIGURATION.md) |
| K10 POH precision / 通电精度 | Reference float display loses a minute at count 16,777,217; API is exact / 参考单精度显示少一分钟，API 精确 | **Preserve exact API: instructed. CLI rounding pending** / **按指示保留精度；CLI 舍入待定**. [Evidence / 证据](MANAGEMENT.md) |
| K10 GUID time / GUID 时间 | Reference uint32/SEL formatter wraps or shows relative time; API retains signed seconds / 参考时间回绕或显示为相对时间 | Preserve raw GUID and signed time; decide CLI timestamp presentation / 建议保留原始值与有符号时间，CLI 显示待定. [Evidence / 证据](IDENTITY.md) |
| K08 System Info strings / 系统信息字符串 | Signed-char long-length behavior, NUL truncation, extra padding and encoding-specific request counts differ / 长度符号性、零字节截断、填充及编码请求数不同 | Preserve declared-length raw values; text/request emulation remains pending / 建议保留声明长度原始值，文本/请求模拟待定. [Evidence / 证据](IDENTITY.md) |
| K08/K10 partial failures / 部分失败 | System Info errors can exit 0 with partial text; channel-info later errors retain prior sections and exit nonzero; malformed cipher records print a prefix and exit 0; user/session scans retain earlier rows on failure / 各类命令的部分输出及退出行为不同，用户/会话扫描失败保留前面记录 | Keep typed failures explicit; settle per-command CLI partial stdout/stderr/exits together / 建议库保持明确错误，逐命令 CLI 部分输出及退出码统一裁决. [Identity](IDENTITY.md), [channel](CHANNEL.md), [users](USERS.md), [sessions](SESSIONS.md) |
| K03/K04/K10 session decoding and selectors / 会话解码与选择器 | Reference PPP port reads the LAN union offset; malformed-length records are padded/truncated or reuse prior fields; uint32 handles truncate to bytes / 参考 PPP 端口取 LAN 偏移，坏长度补零/截断或沿用先前字段，uint32 句柄截成一字节 | Preserve the wire serial port, complete layouts and byte-sized handles; decide CLI emulation separately / 建议保留报文中的串口端口、完整布局及字节范围句柄，CLI 模拟待统一裁决. [43 differences plus one observation / 43 项差异及一项观察](SESSIONS.md) |
| K06/K08 username rendering / 用户名显示 | Reference prints name bytes directly, including commas/quotes/newlines in CSV; three observed cases / 参考直接打印名字字节，CSV 中的逗号/引号/换行也不转义，已有三项观察 | Preserve raw bytes and distinguish missing versus empty names; CLI quoting/logging policy pending / 保留原始字节及缺失/空名字区别，CLI 引用与日志规则待定. [Evidence / 证据](USERS.md) |
| K10 cipher printing / 套件列表显示 | Measured reference prints at most 12 records; multiple unknown labels can alias depending on compiler / 参考最多显示 12 条，多个未知标签可能随编译器出现别名 | Preserve all records and distinct algorithm IDs; do not silently copy truncation or claim equality / 建议保留完整列表与各算法 ID，不静默复现截断或宣称一致；待裁决. [Evidence / 证据](CHANNEL.md) |
| K01/K02 authentication and privilege / 认证与权限 | Suite 17/nonempty credentials/User/role 02 differ from reference options/defaults and role 12 / 与参考认证范围、默认权限和 lookup 位不同 | Keep current defaults while weak/legacy modes and privilege policy await explicit review / 保持当前默认值，弱/旧认证及权限策略待明确审核. [Plan / 计划](IPMITOOL_PARITY_PLAN.md) |
| K04 capability-query fallback / 能力查询回退 | Reference retries without the extended-data bit after a failed query, even on permission denial; API returns the first failure. Both stay suite17/User / 参考首次失败（含权限拒绝）后清除扩展位重查，API 返回首次错误，双方仍为 suite17/User | Keep the single-query default; consider an explicit same-session option with at most one fallback and preserved first completion code; future CLI behavior pending / 建议保留单次查询默认值，后续考虑显式选项：同一会话最多回退查询一次并保留首次完成码；未来 CLI 行为待定. [Six cases / 六项证据](NETWORK_STATUS.md) |
| K03/K10 network response lengths / 网络响应长度 | Authcap/statistics reference ignores extra bytes and prints values for incomplete data; bytes outside supplied responses are not assumed stable / 参考能力/统计查询忽略多余字节，短响应仍打印，未返回字节的取值不假定稳定 | Keep complete-layout checks and raw values; do not emulate unspecified tail reads / 建议保留完整布局校验与原始值，不模拟未指定尾部取值，兼容规则待裁决. [Evidence / 证据](NETWORK_STATUS.md) |
| K04/K06/K08 LAN print scope and failures / LAN print 范围与失败 | Selected IPv4 scope still differs; the new 21-parameter acquisition API reads the omitted fields and stops at measured reference failure points. Four IPv4 extra-byte rejections are corrected; 16 partial-output cases and 8 short-response observations remain / IPv4 选定范围仍有差异，新增 21 参数采集 API 已读取原遗漏字段并在实测参考失败点停止；4 项多余字节拒绝已修正，16 项部分输出和 8 项短响应观察保留 | Preserve raw bytes and optional VLAN errors; complete-layout checks, CLI partial text/formatting and secret-output policy remain open / 保留原始值及可选 VLAN 错误；完整布局校验、CLI 部分输出/格式及秘密显示策略继续待定. [IPv4 evidence / IPv4 证据](LAN_IPV4.md), [acquisition / 采集](LAN_CONFIGURATION.md) |
| K03 packet validation / 报文校验 | Authenticated responder/netfn/LUN/checksum acceptance differs / 已认证报文的相关字段接受行为不同 | Retain current checks pending decision; stricter is not equivalent / 待裁决前保留检查，更严格不等于一致. [24-case evidence / 24 项证据](COMPARISON.md) |
| K04/K08 bounds and cleanup / 边界与清理 | No retries, whole-operation bounds, strict record/metadata failures and local abort differ / 无重试、整体限制、严格校验及本地中止有差异 | Preserve bounded reads now; review retry, partial-result and cleanup contracts together / 当前保留有界读取，重试、部分结果和清理合同统一审核 |
| K05/K06 controls and secrets / 控制与秘密 | Arbitrary writes/controls and most reference credential/logging paths are not implemented; CLI has only `-E` environment credentials / 任意写控制及多数参考凭据/日志路径未实现，CLI 仅有 `-E` 环境凭据 | No expansion into controls, argv/file/prompt secrets or packet logging in this batch / 本批不扩展控制、argv/文件/提示凭据或报文日志；其他路径继续未完成 |
| K07/K09 environments / 环境 | Single-peer native transport and one four-interface reference profile do not cover all platforms/builds / 单对端传输与首个四接口 profile 不覆盖全平台/构建 | Keep missing transports, profiles and hardware visible; never replace missing evidence with PASS / 缺失接口、构建和硬件继续明确标记，不以通过替代证据 |

The [LAN policy SDK increment](LAN_POLICY.md) implements normal counted-ID,
fixed-privilege and lockout-policy decoding over existing raw fields. It does not
resolve K06/K08/K10 SNMP plaintext, incomplete-count/length rendering, or partial
stdout/stderr/exit/cleanup decisions. Its selected projections are not a complete CLI.

[LAN 策略 SDK 增量](LAN_POLICY.md)补齐正常计数 ID、固定权限和锁定策略解码；SNMP 明文、
缺失计数/坏长度显示及部分 stdout/stderr/退出/清理裁决继续未决，不把选定投影称为完整 CLI。

The recommendations above are proposals. Keep unresolved differences in the
acceptance matrix when assessing full equivalence.

以上为建议。评估完整一致性时，应在验收矩阵中保留尚未解决的差异。
