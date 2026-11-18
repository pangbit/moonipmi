# LAN alert destination reads / LAN 告警目的地读取

The unreleased APIs read the destination range and every field used by pinned
ipmitool 1.8.19 `lan alert print <channel> [destination]`. They expose configured
destinations, not delivery status or a test alert. C04 remains partial/divergent:
alert writes, full CLI acceptance, IPv6 and hardware acceptance are still missing
or unverified. The [read-only CLI](CLI.md) now renders single/all destinations,
and [automatic channel selection](LAN_DISCOVERY.md) is available through both
`lan_alerts_auto` and `lan alert print` without a channel.

未发布 API 可读取固定 ipmitool 1.8.19 `lan alert print <channel> [destination]` 使用的
编号范围和全部字段，返回已配置目的地，不表示投递状态或发送测试告警。C04 继续部分实现/存在差异；
告警写入、完整 CLI 验收、IPv6 及实机验收仍缺失或未验证；[只读 CLI](CLI.md) 已接入单项/枚举呈现，
`lan_alerts_auto` 和省略通道的 `lan alert print` 均提供[自动通道选择](LAN_DISCOVERY.md)。

```moonbit
let count = client.lan_alert_count(channel=1)
let destination = client.lan_alert_destination(1, 0, timeout_ms=10000)
let alerts = client.lan_alerts(1, timeout_ms=10000)
// count.maximum_destination is inclusive: zero still identifies destination 0.
// Each alerts.destinations entry retains type_response/address_response.
// entry.configuration() decodes a successful entry or raises ProtocolError.
```

| API / 数据 | Read and interpretation / 读取与解释 |
|---|---|
| `lan_alert_count(channel~=14)` / `LanAlertCount` | Parameter 17, selector 0; low four bits give the maximum destination; revision and all response bytes retained / 参数 17、选择器 0；低四位为最大编号，保留修订及完整响应 |
| `LanAlertType` | Parameter 18; returned destination byte, acknowledge bit 7, type bits 2..0, whole timeout/retry-interval byte, retry count bits 2..0 / 参数 18；返回的目的地字节、确认位 7、类型位 2..0、完整时限/重试间隔字节及重试次数低三位 |
| `LanAlertType.kind_description()` | `PET Trap`, `OEM 1`, `OEM 2`, otherwise `Unknown`, matching reference / 与参考相同的三种名称及未知值 |
| `LanAlertAddress` | Parameter 19; returned destination byte and address-format high nibble. Format zero supplies gateway bit 0, four IP bytes and six MAC bytes; other formats retain raw data with `ipv4=None` / 参数 19；返回的目的地字节及地址格式高半字节；格式 0 解释网关位 0、四字节 IP 和六字节 MAC，其他格式只保留 raw，`ipv4=None` |

Requests are exactly `0c/02 [channel, parameter, destination, 0]`. Explicit channels
are 1..14. Count reads have no medium preflight. Single and all-destination reads
perform one `06/42` LAN-medium check (4 or 6), then read parameter 17. The advertised
maximum is masked with 15: enumeration includes 0 through that maximum even when
it is zero, with at most 16 entries and 34 commands. A single selector accepts
0..255 locally, then must fit the advertised range before parameters 18/19 are read.
The requested selector and each returned destination byte remain distinct.

请求恰为 `0c/02 [channel, parameter, destination, 0]`，显式通道为 1..14。
单独读取编号范围不预查介质；单目的地及枚举先执行一次 `06/42` LAN 介质检查（4 或 6），再读
参数 17。最大编号取低四位，枚举始终包含 0 到该编号（即使最大编号是 0），最多 16 项、34 次命令。
单项本地允许 0..255，但必须落在声明范围内才读取参数 18/19。请求选择器与响应内目的地字节分别保留。

Successful count/type/address layouts need at least 2/5/14 bytes including revision;
extra bytes remain in `raw`. Unknown address formats still need the complete
reference address layout. Single-destination failures raise. Enumeration follows
the reference's per-entry continuation: a failed or short type response skips its
address query; a failed or short address response completes that failed entry;
both continue to the next selector. `LanAlertRead` retains the actual completion
codes and bytes; `configuration()` raises for that entry rather than treating it
as a valid destination. A completed enumeration can therefore contain failed entries.

成功的计数/类型/地址响应至少包含 2/5/14 字节（含修订），多余字节仍在 `raw` 中。
未知地址格式也要求参考使用的完整地址布局。单目的地失败会抛错。枚举按参考逐项继续：类型响应失败
或过短时跳过该项地址查询，地址响应失败或过短时保留该失败项；随后继续下一个编号。
`LanAlertRead` 保留准确完成码及字节，失败项的 `configuration()` 会抛错，不会成为有效目的地。
因此已完成的枚举仍可能包含失败项。

The overall timeout defaults to 10000 ms and accepts 1..60000. Exchange failures
or that deadline abort the local session; no atomic snapshot or partial CLI output
is promised. Existing authentication, privilege, transport/retry and error-output
decisions are unchanged. No `Set LAN Configuration Parameters`, alert transmission
or real-device control command is sent.

整体时限默认 10000 ms，允许 1..60000。交换失败或超时会中止本地会话；不保证原子快照或部分 CLI
输出。既有认证、权限、传输/重试和错误输出裁决保持原状。不发送 Set LAN Configuration Parameters、
告警投递或实机控制命令。

## Focused verification / 针对性验证

```sh
moon test lan_alert_test.mbt lan_alert.mbt --target native --deny-warn --frozen
moon build examples/diagnostics --target native --deny-warn --frozen
python3 tools/lan_alert_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/examples/diagnostics/diagnostics.exe \
  --output _build/lan-alert-comparison.json
```

The native cases cover masks, complete raw retention, unknown formats/types and
required response layouts. The focused checker records 41 client executions / 24
leaves: five named field/order projections, one raw count projection, seven
rejection/order cases, four per-entry continuation cases and seven moon-only
boundaries. It compares actual reference stdout for the selected fields, verifies
request order and raw responses, and covers zero/maximum ranges, both LAN media,
non-echoed destination bytes, failures and the overall deadline. These leaves do
not exhaust LAN or CLI behavior. Incomplete count data is a moon-only boundary;
unsupplied reference tail bytes are not assumed stable.

原生用例覆盖掩码、完整 raw 保留、未知格式/类型及必需响应布局。针对性检查器记录 41 次客户端执行、
24 个叶项：5 项命名字段/顺序映射、1 项 raw 计数映射、7 项拒绝/顺序、4 项逐项失败后继续及
7 项本库边界。检查选定字段的实际参考 stdout、请求顺序和原始响应，覆盖零/最大范围、两种 LAN
介质、不回显的目的地字节、失败及整体时限。这些用例未穷尽 LAN 或 CLI 行为。计数响应不完整属于
本库边界，不假设参考未收到的尾部字节稳定。

Reference: [pinned `ipmi_lanp.c`](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp.c),
`is_alert_destination`, `ipmi_lan_alert_print`, `ipmi_lan_alert_print_all` and `ipmi_lan_alert`.
