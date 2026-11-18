# Boot option reads / 启动参数读取

The library adds `Client.boot_parameter(parameter, set_selector=0,
block_selector=0)`, `Response.boot_parameter()` and
`BootParameter.boot_flags()`. This closes the missing Get System Boot Options
transport/header path and the complete five-byte Boot Flags layout (parameter 5).
The [parameter-5 CLI](BOOT_FLAGS_CLI.md), [parameter 0..4 CLI](BOOT_STATE_CLI.md)
and [parameter-6 CLI](BOOT_INITIATOR_CLI.md) are available separately. Parameters
0..4 and 6 are interpreted inside the CLI; the public SDK still exposes their raw
data. The later [mailbox block SDK](BOOT_MAILBOX.md) decodes parameter 7's binary
block layouts. The [explicit mailbox hex CLI](BOOT_MAILBOX_CLI.md) now provides
single-block parameter-7 output with an explicit registry file; text/enumeration
and complete name-data discovery remain work to do.

库新增上述三个接口，补齐 `Get System Boot Options` 的传输/响应头和参数 5「Boot Flags」
完整五字节解码。[参数 5 CLI](BOOT_FLAGS_CLI.md)、[参数 0–4 CLI](BOOT_STATE_CLI.md)及
[参数 6 CLI](BOOT_INITIATOR_CLI.md)已单独接入，0–4/6 在 CLI 内解释，公共 SDK 仍返回原始数据；
后续[邮箱块 SDK](BOOT_MAILBOX.md)解码参数 7 二进制块，[显式邮箱 CLI](BOOT_MAILBOX_CLI.md)接入
单块十六进制和指定表名称；文本/枚举及完整名称数据发现仍待完成。

## One read / 单次读取

The client sends exactly one Chassis `00/09` command, with three request bytes:
parameter selector, set selector and block selector. All arguments are `Byte`.
Like fixed ipmitool 1.8.19, the parameter's reserved high bit is cleared, so `0x85`
selects parameter 5. Set/block selectors retain all eight bits. The reference
`chassis bootparam get <parameter> [set-selector]` command leaves the block
selector at zero; nonzero block-selector checks use the reference's `raw` read.
There is no `00/08` setter, acknowledgement, set-in-progress transaction or power
action in this API.

客户端仅发送一次 `00/09`，请求三个字节分别为参数、set selector 和 block selector，入参均为
`Byte`。按固定参考清除参数高位（如 `0x85` 读取参数 5），另外两个 selector 保留八位。
参考 `chassis bootparam get` 的 block selector 固定为零，非零 block 通过参考 `raw` 读取对照。
本接口无 `00/08` 设置、确认、set-in-progress 事务或电源动作。

The specification lists `00/09` at **Operator** privilege. The client retains its
existing User session and does not elevate or fall back. A real BMC can reject
the request as insufficient privilege. User-level loopback successes do not
establish real-device permission acceptance. The existing RAKP lookup-bit
difference is also retained: these SDK/reference tests use roles `0x02`/`0x12`.

规范将 `00/09` 列为 **Operator**。客户端仍使用既有 User 会话，不提权或回退；实机可能返回
权限不足。User 级回环成功不能证明实机权限验收通过。本批 SDK/参考角色分别为 `0x02`/`0x12`，
既有 RAKP lookup 位差异保持未决。

## Returned fields / 返回字段

`BootParameter` exposes the complete version byte (including reserved high bits),
the reported low-seven-bit parameter selector, its invalid/locked bit, parameter
`data`, and the complete `raw` response including both header bytes. At least two
header bytes and a successful completion are required. Unknown versions/selectors,
invalid/locked flags and additional bytes are retained, rather than rejected.

`BootParameter` 返回完整版本字节（含保留高位）、响应报告的低七位参数编号、invalid/locked 位、
参数 `data` 以及含两个响应头字节的完整 `raw`。要求成功完成码和至少两个头字节；未知版本/编号、
invalid/locked 标志及额外字节保留，不猜测含义或拒绝其读取。

`BootFlags` requires reported parameter 5 and at least five data bytes. It decodes
valid/persistent/EFI, CMOS clear, keyboard lock, boot device, screen/reset/power/
sleep locks, BIOS verbosity, progress traps, password-bypass flag, console
redirection, shared mode, BIOS mux override and device instance. Reserved numeric
selectors stay numeric; reserved bits and all extra data remain in `raw`. These
fields report stored options and do not apply them.

`BootFlags` 要求响应编号为 5、数据至少五字节，解码上述全部标志和数值 selector，包括参考只在
原始数据中显示的第五字节 device instance。保留数值不猜测，保留位和额外数据留在 `raw`；
这些字段仅报告已存配置，不会应用配置。

The reference interprets the first four flag bytes without checking the required
fifth byte. Our five-byte requirement is an explicit retained short-response
difference. Empty/short headers and other incomplete flag layouts are checked
locally, without executing reference unchecked reads. Completion diagnostics and
SDK exception/local-abort versus reference CLI/remote-close behavior remain
different. No full error/cleanup or boot-parameter CLI acceptance is claimed.

参考未检查第五字节就解释前四字节；本库五字节要求属于明确保留的短响应差异。其他缺失字段仅测
本库拒绝，不执行参考未检查读取。完成码诊断及 SDK 异常/本地中止与参考 CLI/远端关闭差异保留，
不表示错误/清理或完整启动参数 CLI 验收通过。

## Focused evidence / 针对性证据

```sh
moon test boot_options_test.mbt boot_options.mbt --target native --deny-warn --frozen
moon build examples/diagnostics --target native --deny-warn --frozen
python3 tools/diagnostics_fields_check.py --boot-options \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/examples/diagnostics/diagnostics.exe \
  --output _build/boot-options-comparison.json
```

The separate mode has 65 executions / 36 leaves: 20 complete Boot Flags stdout
**projections from library fields**, four raw request/response comparisons, two
affected SDK regressions, three retained differences and seven local boundaries.
It covers all sixteen boot-device values, every verbosity/console/mux value,
invalid/locked and unknown versions, selectors at byte boundaries, extra bytes,
completion `80`/`d4` and missing fields. These are not executions of a compatible
moonipmi boot-parameter CLI. Native tests isolate all forty flag bits and check
raw/header/error boundaries, plus the checked public example (four tests total).

独立模式含 65 次执行、36 个叶项：20 项由库字段投影出的完整参考 Boot Flags 文本、4 项原始
请求/响应对照、2 项受影响 SDK 回归、3 项保留差异和 7 项本库边界。它们不是本库兼容 CLI 的
执行结果。四项原生测试包含全部四十位隔离、响应头/原始数据/错误边界及可执行公共示例。

The comparison exercises selected synthetic boot layouts. Operator permission
on hardware, completion and session-cleanup differences, and full CLI parity
remain open.

对照覆盖选定的合成启动布局。Operator 实机权限、完成码与会话清理差异及完整 CLI 兼容仍待验证。

Pinned reference: [Get Boot Parameter parser and request](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c).
Protocol layouts and privileges: [IPMI 2.0 specification](https://www.intel.com/content/dam/www/public/us/en/documents/product-briefs/ipmi-second-gen-interface-spec-v2-rev1-1.pdf),
section 28.13, the Boot Option Parameters table and the command privilege table.
