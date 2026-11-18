# LAN IPv4 header and ARP reads / LAN IPv4 头和 ARP 读取

`Client::lan_ipv4_header_and_arp` reads the stored IPv4 header, ARP enable
bits and gratuitous ARP interval on a selected BMC channel. Call the field
decoders directly when a raw acquisition already contains these parameters.
Each decoded value includes the original `LanParameterField`.

`Client::lan_ipv4_header_and_arp` 读取指定 BMC 通道的 IPv4 头、ARP 使能位和无偿
ARP 间隔。已有原始采集结果时可直接调用各字段的解码方法。每项解码值都附带原始字段。

```moonbit
let settings = client.lan_ipv4_header_and_arp(1, timeout_ms=10000)
let ttl = settings.header.ttl
let responds_to_arp = settings.arp_control.arp_responses_enabled
let interval_ms = settings.gratuitous_arp_interval.milliseconds
let header = client.lan_parameter(IpHeader, channel=1).ipv4_header()
```

| Selector / 参数 | Decoded fields / 解码 |
|---|---|
| 7 | Byte 1 is TTL. Flags use byte 2 mask `0xe0`. Precedence and type of service use byte 3 masks `0xe0` and `0x1e`. The masked values keep their original bit positions. / 第 1 字节是 TTL，标志、优先级和服务类型保留掩码后的原始位位置。 |
| 10 | Bit 1 enables BMC ARP responses. Bit 0 enables BMC gratuitous ARP. These bits report stored settings. / bit 1 为 BMC ARP 应答使能，bit 0 为 BMC 无偿 ARP 使能。 |
| 11 | The configured interval is `(encoded + 1) * 500` milliseconds. `ipmitool_print_seconds()` returns the whole-second value that ipmitool 1.8.19 prints with one decimal place. / SDK 保留毫秒精度，参考显示方法返回格式化前截去半秒的整秒数。 |

For example, parameter 11 byte `0x02` represents 1500 ms and the reference
prints `1.0 seconds`. Byte `0xff` yields 128000 ms and displays as
`128.0 seconds`. Revision, reserved bits and any trailing bytes stay available
in the raw field. The raw decoder requires the known prefix for each parameter.
[IPMI 2.0 table 23-4](https://www.intel.com/content/dam/www/public/us/en/documents/product-specifications/ipmi-v2-rev1-1-spec-errata-6-markup.pdf#page=344), [ipmitool 1.8.19 display code](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp.c#L771).

例如参数 11 的 `0x02` 表示 1500 ms，参考显示 `1.0 seconds`。`0xff` 表示
128000 ms，显示 `128.0 seconds`。原始字段保留修订、保留位和尾部字节，原始解码器
要求各参数的已知前缀完整。

The combined API sends `0c/02 [channel, selector, 0, 0]` for 7, 10 and 11 in
that order. It accepts channels 1–14 and shares one deadline across the group
(default 10000 ms, range 1–60000). Its requests are limited to these three
selectors. Any failed read aborts the group without partial results. Parameters
10 and 11 are optional in the specification. An unsupported response is
reported as a completion error, without supplying a substitute interval.

组合 API 按 7、10、11 的顺序发送 `0c/02 [channel, selector, 0, 0]`，通道范围
1–14，共用一个整体时限，默认 10000 ms，允许 1–60000 ms。本组只请求这三项。任何
读取失败都会中止，不返回部分结果。参数 10、11 在规范中为可选项，不支持时返回完成码错误。

## Focused evidence / 定向证据

`tools/lan_ipv4_header_arp_check.py` uses synthetic loopback data for 26
executions and 16 comparison cases per platform. Seven compare SDK fields,
complete revisions/raw bytes and the three selected reference lines. Three
retain the difference between a group error and the reference's partial output
and remote close. Six exercise local short responses, input validation and
the shared deadline. The reference's full `lan print` reads all 21 fixture
parameters. The SDK trace checks only the three new reads. The five affected
native tests cover masks, independent ARP bits, exact and displayed intervals,
wrong parameter kinds and the existing raw-layout regression.

每平台用合成回环数据执行 26 次，共 16 个用例。7 项核对解码值、完整原始字段及参考的
三行文本。3 项记录组读取错误与参考部分输出、远端关会话的差异。6 项只测本库的短响应、
参数校验及整体时限。参考执行完整 `lan print` 并读取 21 个合成参数，新 SDK 只发本组三次读取。
5 项相关原生测试覆盖掩码、两项独立使能位、精确与显示间隔、错误参数类型和既有 raw 布局。

The `native` CI job is configured to run this comparison on macOS and Ubuntu. It
builds an unpatched ipmitool 1.8.19 from upstream commit
`19d78782d795d0cf4ceefe655f616210c9143e62` and verifies the build fingerprints
with `--reference-profile`. The comparison checks request order, where the group
stops on error, and the shared deadline. CI retains the JSON report with the
other comparisons. Each profile identifies its runner's build, using a
synthetic registry and fingerprinted dependencies. Validation covers synthetic
loopback.

`native` CI 作业在 macOS 和 Ubuntu 矩阵中运行此对照，从上游固定提交构建未打补丁的
ipmitool 1.8.19，通过 `--reference-profile` 核对构建指纹。对照校验请求顺序、组读取
失败后的停止位置及整体时限，并保留 JSON 报告。每份清单对应所在运行环境的构建，
使用合成注册表并记录依赖指纹。验证范围限于合成回环。

The checker covers SDK fields and selected reference text. C04 remains partial.
Full `lan print` requires configuration state and authentication interpretation
as well as decisions on SNMP byte display, malformed layouts and counts, partial
output, exits and cleanup. [Full LAN scope and pending decisions](LAN_POLICY.md).

检查器覆盖 SDK 字段和选定的参考文本，C04 仍是部分覆盖。完整 `lan print` 还需解读配置状态与认证，
并确定 SNMP 字节、坏布局与计数、部分输出、退出及清理行为。[完整 LAN 范围与待定事项](LAN_POLICY.md)。
