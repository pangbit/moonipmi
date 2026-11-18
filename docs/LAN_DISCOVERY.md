# LAN channel discovery / LAN 通道发现

The unreleased discovery APIs query channel metadata on an already connected BMC.
They implement the pinned ipmitool 1.8.19 discovery path for `lan print`/`printconf`,
`lan alert print` and `lan stats get` without a channel argument. They do not search
hosts, change the connected peer, or negotiate authentication/privilege.

未发布的发现 API 仅查询已连接 BMC 内的通道信息，对应固定 ipmitool 1.8.19 在省略通道参数时的
`lan print`/`printconf`、`lan alert print` 和 `lan stats get` 路径。不搜索主机、不改变连接对端，
也不协商认证或权限。

The [restricted statistics CLI](CLI.md) uses this discovery path when its channel
argument is omitted. / [受限统计 CLI](CLI.md) 在省略通道参数时使用本发现路径。

```moonbit
let channel = client.find_lan_channel() // Int32?, first matching queried channel
let (config_channel, parameters) = client.lan_configuration_auto()
let (alert_channel, alerts) = client.lan_alerts_auto()
let (stats_channel, statistics) = client.lan_statistics_auto(timeout_ms=10000)
```

| API | Behavior / 行为 |
|---|---|
| `find_lan_channel(start~=1, timeout_ms~=10000)` | `start` is a byte; return the first matching queried channel or `None` / 起点为字节，返回首个匹配的请求通道或 `None` |
| `lan_configuration_auto(timeout_ms~=10000)` | Discovery, two selected-channel checks and all 21 print parameter reads; return `(channel, parameters)` / 发现、两次选中通道复查、全部 21 项 print 参数读取，返回通道及参数 |
| `lan_alerts_auto(timeout_ms~=10000)` | Discovery, one selected-channel check and existing bounded alert enumeration; return `(channel, alerts)` / 发现、一次选中通道复查及既有有界告警枚举，返回通道及结果 |
| `lan_statistics_auto(timeout_ms~=10000)` | Discovery, two selected-channel checks and a non-clearing read; return `(channel, statistics)` / 发现、两次选中通道复查及不清零读取，返回通道及统计 |

Discovery sends `06/42 [channel]` in ascending order, starting at 1 by default and
stopping before 14. Start 0 skips zero without a request; start 14..255 returns
`None` without a channel query. A successful response must contain exactly nine
bytes; the medium's low seven bits must be 4 or 6. Nonzero completions, malformed
lengths and other media are skipped, matching `ipmi_get_channel_medium` and
`find_lan_channel`. The returned selection is the queried number, even if the
response reports a different channel. Channel 14 remains available to explicit
APIs but is excluded from automatic discovery by the pinned reference.

发现按编号升序发送 `06/42 [channel]`，默认从 1 开始，在 14 之前停止。起点 0 会跳过零且不发请求；
起点 14..255 不查询通道而返回 `None`。成功响应须恰为九字节，介质低七位为 4 或 6。
非零完成码、错误长度及其他介质均跳过，与 `ipmi_get_channel_medium` 和 `find_lan_channel` 相同。
返回请求的编号，即使响应报告不同通道。显式 API 仍可使用通道 14；固定参考的自动发现不查询它。

There are at most 13 discovery queries. The automatic acquisition APIs fail when
no match exists, without querying channel zero or reading parameters. After a
match, they preserve each command's reference medium-recheck sequence and do not
resume discovery if that recheck fails. Maximum read-command counts, including
discovery, are 36 for configuration, 47 for alerts and 16 for statistics.

发现最多查询 13 次。自动采集在没有匹配时失败，不查询通道零或读取参数。找到后保留各参考命令的
介质复查顺序；复查失败不会继续寻找其他通道。含发现过程的读取命令上限分别为配置 36 次、告警
47 次、统计 16 次。

Timeouts accept 1..60000 ms. Each automatic API shares one overall deadline across
discovery and acquisition. I/O, authentication or packet-framing failures retain
the existing abort behavior; they are not treated as an unsupported channel.
Probe diagnostic text and later partial CLI output are not rendered by these
typed APIs. Existing explicit APIs retain their read order and output adapters;
alert entry errors, raw parameters and other pending CLI/security decisions remain
as documented in [LAN configuration](LAN_CONFIGURATION.md), [alerts](LAN_ALERTS.md)
and [network status](NETWORK_STATUS.md). C04 remains partial/divergent.

时限允许 1..60000 ms，自动 API 的同一整体时限覆盖发现及采集。I/O、认证或报文格式失败仍按既有
契约中止，不会当作不支持的通道跳过。类型化 API 不呈现探测诊断文本或后续部分 CLI 输出。
显式 API 保持原读取顺序和输出适配；告警逐项错误、原始参数及其他 CLI/安全裁决继续保留，见
[LAN 配置](LAN_CONFIGURATION.md)、[告警](LAN_ALERTS.md)及[网络状态](NETWORK_STATUS.md)。
C04 仍为部分实现/存在差异。

## Focused checks / 针对性检查

```sh
moon test lan_discovery_wbtest.mbt --target native --deny-warn --frozen
moon build examples/diagnostics --target native --deny-warn --frozen
python3 tools/lan_discovery_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/examples/diagnostics/diagnostics.exe \
  --output _build/lan-discovery-comparison.json
```

The focused fixture records 38 executions / 26 leaves: six discovery/acquisition
projections, three existing-explicit-API regressions, one reference alias, six
rejection/sequence cases, five direct-helper cases and five moon-only boundaries.
It covers first/last match, excluded channel 14, reserved medium bits, non-echoed
channel bytes, completion/length errors, post-selection medium changes, parameter
failure and the shared deadline, using only a fixed synthetic localhost peer.
Selected field/raw comparisons do not establish complete LAN or CLI equivalence.

针对性 fixture 记录 38 次执行、26 个叶项：6 项发现/采集映射、3 项既有显式 API 回归、1 项参考别名、
6 项拒绝/顺序、5 项直接辅助 API 及 5 项本库边界。覆盖首个/最后匹配、排除通道 14、介质保留位、
不回显的通道编号、完成码/长度错误、选中后的介质变化、参数失败及共享时限，仅使用固定本地合成
对端。选定字段及 raw 对照不能证明完整 LAN 或 CLI 一致。

The checker covers discovery and read acquisition on loopback. Other
authentication methods, transports, full CLI parity and hardware behavior
remain open.

检查器覆盖回环环境的发现与读取采集。其他认证方式、传输、完整 CLI 兼容及实机行为仍待验证。

Reference: pinned [LAN entry points and discovery](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp.c)
and [channel medium helper](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_channel.c).
