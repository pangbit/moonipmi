# DCMI capabilities, temperature and identification / DCMI 能力、温度与标识

The read-only DCMI CLI on the existing suite-17/User transport provides
`dcmi discover` (`2c/01`), `dcmi get_temp_reading` (`2c/10`),
`dcmi asset_tag` (`2c/06`), `dcmi get_mc_id_string` (`2c/09`) and
`dcmi power reading` (`2c/02`, mode 01) and `dcmi power get_limit` (`2c/03`).
Acceptance evidence comes from
synthetic localhost peers and the pinned ipmitool 1.8.19 build.

既有 suite 17/User 传输上提供 `dcmi discover`（`2c/01`）、`dcmi get_temp_reading`
（`2c/10`）、`dcmi asset_tag`（`2c/06`）、`dcmi get_mc_id_string`（`2c/09`）、
`dcmi power reading`（`2c/02`，模式 01）及 `dcmi power get_limit`（`2c/03`）只读入口。
验收使用本机合成对端与固定 ipmitool 1.8.19。

```moonbit
let capabilities = client.dcmi_capabilities(1)
let inlet_page = client.dcmi_temperatures(0x40, entity_instance=0)
let readings = client.dcmi_temperature_readings()
let report = client.dcmi_temperature_report()
let tag = client.dcmi_asset_tag()
let controller_id = client.dcmi_controller_id()
```

## Capabilities / 能力读取

`dcmi_capabilities(selector)` accepts selectors 1..5 and sends
`[dc, selector]`. Every successful response starts with group extension `dc`,
retains its complete `raw` bytes, and contains little-endian conformance and a
parameter revision. Selectors 1..4 require exactly eight bytes; selector 5
requires exactly sixteen. Accepted conformance values are 1.0, 1.1 and 1.5
(`01 00`, `01 01`, `01 05` on the wire); only parameter revisions 1 and 2 are
accepted. Invalid selectors fail before a request.

`dcmi_capabilities(selector)` 接受选择器 1..5，发送 `[dc, selector]`。成功响应必须以组扩展
`dc` 开头，完整保留 `raw`，并解释小端 conformance 和参数 revision。选择器 1–4 严格要求
八字节，选择器 5 严格要求十六字节；接受 1.0/1.1/1.5（线上字节依次为 `01 00`、`01 01`、`01 05`）及参数修订
1/2。非法选择器在请求前失败。

The direct `discover` CLI follows the reference's table and reads selectors
1–4. The SDK also exposes the accepted raw layout for selector 5, which
describes the reporting periods for enhanced power statistics.
Normal output includes all reported mandatory, optional, identification,
temperature and manageability bits, SEL rollover/entry counts, power-controller
address/channel/revision, and LAN/serial availability. It preserves reference
labels such as `Managebility` and `inlet/cpu/baseboard`, spacing and final blank
line. `-c` does not change this command's output.

直接 `discover` CLI 按参考表读取选择器 1–4。SDK 也能保留受支持布局下的选择器 5 原始数据，
该选择器描述增强功率统计的报告周期。正常输出覆盖强制/可选/标识/温度/可管理性位、SEL
滚动与条目数、功率控制器地址/通道/修订以及 LAN/串口可用性，保留 `Managebility`、
`inlet/cpu/baseboard` 等参考标签、空格和末尾空行。`-c` 不改变该命令输出。

The optional `Power management available` line is the device's advertised
capability. Selector 3 describes its reported location. Use `dcmi power reading`
when this capability applies to the addressed peer. The mode-01 reply
supplies measurement availability separately.

`Power management available` 是设备声明的可选能力，选择器 3 给出报告的控制器位置。
对当前直接连接的控制器用 `dcmi power reading` 读取时，以模式 01 回复中的状态判断本次是否有读数。

## Temperature readings / 温度读取

`dcmi_temperatures_response(entity, entity_instance~)` accepts inlet `40`, CPU
`41` or baseboard `42`, with an instance offset in 0..255. It sends
`[dc, 01, entity, entity_instance, 00]`. The typed page decoder requires group
`dc`, at most eight two-byte readings, exact `3 + 2 * count` length and a count
within the reported total and requested offset. Each reading retains its entity,
instance, sign bit and seven-bit magnitude, including negative zero.

`dcmi_temperatures_response(entity, entity_instance~)` 接受 inlet `40`、CPU `41` 或 baseboard
`42`，实例偏移范围 0..255，发送 `[dc, 01, entity, entity_instance, 00]`。类型化页解码要求
组扩展 `dc`、至多八个双字节读数、精确 `3 + 2 * count` 长度，且数量不超出报告总数和请求偏移。
每条读数保留实体、实例、符号位和低七位幅值，包括负零。

`dcmi_temperature_report()` follows the reference acquisition sequence for all
three entities: first probe the total, then read pages of at most eight with the
offset in byte four and instance-start byte fixed to zero. The first probe's
readings are not duplicated in the result. A nonzero probe completion records a
skipped entity; subsequent page completion failures, malformed pages or a total
that changes during pagination abort the operation. The report contains ordered
readings and structured skipped-entity completion codes. The convenience
`dcmi_temperature_readings()` returns only the readings. Acquisition has a
10-second overall deadline; there are no automatic retries.

`dcmi_temperature_report()` 按参考顺序处理三个实体：先探测总数，再以至多八个为一页读取，
偏移位于第四请求字节，第五字节实例起点固定为零；探测响应中的读数不会在结果中重复。
探测完成码非零时记录跳过实体；后续分页完成码、坏页或分页中总数变化使操作失败。报告包含有序
读数和结构化跳过原因；便捷方法 `dcmi_temperature_readings()` 只返回读数。采集整体时限 10 秒，
不自动重试。

The CLI prints reference entity headings and signed Celsius values. Skipped
entities also produce the reference DCMI completion diagnostic on stderr while
other entities remain successful. Reads are buffered before stdout rendering,
so a malformed later page produces no partial MoonBit list.

CLI 输出参考实体标题及带符号摄氏温度。跳过实体时也在 stderr 输出参考 DCMI 完成码诊断，
其他实体仍正常返回。读取完成后才渲染 stdout，因此后续坏页不会留下本库部分清单。

## Platform asset tag / 平台资产标签

`dcmi asset_tag` reads the platform label. A slot-specific Product Asset Tag
comes from that slot's FRU capture. `Client::dcmi_asset_tag()` first requests
the tag length with `dc 00 00`, then retrieves up to four chunks of at most
16 bytes. It checks the group ID, exact chunk length, total of at most 63 bytes,
and consistent length and completion code across replies. A failed or changed
read reports an error without printing a partial tag. The overall deadline is
10 seconds. [DCMI 1.5 §6.4.2](https://www.intel.com/content/dam/www/public/us/en/documents/technical-specifications/dcmi-v1-5-rev-spec.pdf#page=35)

`DcmiAssetTag.raw` preserves the complete stored bytes. The SDK keeps
`completion_code` 0x80–0x83 with the data for FRU-derived encodings. The CLI
prints a printable ASCII tag with the ipmitool label and spacing. Other bytes
or an encoding completion are shown in hex with the completion code. The
reference prints a prefix when a later chunk fails and rejects an encoding
completion on its initial length request. [Pinned ipmitool reader](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_dcmi.c#L1056-L1092)

`dcmi asset_tag` 读取整台平台的标签。槽位部件的产品资产标签来自该槽位的 FRU 快照。
`Client::dcmi_asset_tag()` 先用 `dc 00 00` 读取长度，随后最多读四块，每块至多 16 字节。
检查组 ID、块长度、总长上限 63 字节，以及各回复的总长和完成码是否一致。读取失败或变化时
报错，不输出一半标签。整体时限为 10 秒。SDK 保留完整 `raw` 字节及 FRU 编码用的
`completion_code` 0x80–0x83。CLI 按参考格式显示可打印 ASCII，其余字节或带编码完成码的标签
按十六进制显示并带上完成码。参考在后续分块失败时保留先前的输出，并在初次读取长度时拒绝编码完成码。

## Management controller identifier / 管理控制器标识

Use `dcmi get_mc_id_string` to compare the reported controller name with the
expected DHCP Option 12 name in a management inventory. Get Device ID supplies
firmware and device information. The DCMI asset tag labels the platform, and a
saved FRU image supplies that area's asset fields. The controller name read
only supplies the reported name string. [DCMI 1.5 §6.4.6.1, Table 6-10](https://www.intel.com/content/dam/www/public/us/en/documents/technical-specifications/dcmi-v1-5-rev-spec.pdf#page=37)

`Client::dcmi_controller_id()` first requests one byte at offset zero and
uses the accompanying reported length to read up to four chunks of 16 bytes
or less. The returned `Bytes` contain the 0–63 counted bytes, excluding the
terminator. A zero-length reply yields an empty name. The read verifies the
group, completion, chunk lengths, reported total and the repeated first byte.
It has a ten-second deadline and returns a complete name or an error. The CLI
matches ipmitool's label and spacing for printable ASCII and shows other bytes
in hex. If a later page fails, ipmitool may print a prefix. MoonIPMI reports
the error with empty stdout. [Pinned ipmitool reader](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_dcmi.c#L1193-L1231)

用 `dcmi get_mc_id_string` 将控制器报告的名称与盘点清单里预期的 DHCP Option 12 名称核对。
Get Device ID 提供固件和设备信息，DCMI 资产标签标识整台平台，FRU 镜像提供相应区域的资产字段。
`Client::dcmi_controller_id()` 先从偏移 0 读 1 字节，按返回的总长再读取最多四块，每块至多
16 字节。SDK 返回 0–63 个原始字节，计数排除结尾 NUL，长度为零时返回空名称。检查组 ID、完成码、
页长、总长和重复读取到的首字节。整次读取限时十秒。CLI 按参考格式展示可打印 ASCII，其余字节显示
为十六进制。后续页面失败时参考可能保留前段输出，MoonIPMI 报错且 stdout 为空。

## System input power / 整机输入功率

`dcmi power reading` and `Client::dcmi_power_reading()` issue one direct
`2c/02` mode-01 request to the current peer. `DcmiPowerReading` preserves the
four reported watt fields, raw IPMI timestamp, sampling period in milliseconds
and raw state byte. Use the watt values when `measurement_active()` is true.
The CLI matches ipmitool's active text, including its conversion of the
sampling period to whole seconds. With measurement inactive the CLI reports
the state and omits the watt values. An unsupported command or other failed
completion is an error. [DCMI 1.5 §6.6.1](https://www.intel.com/content/dam/www/public/us/en/documents/technical-specifications/dcmi-v1-5-rev-spec.pdf#page=42)

For offline use, pass the saved direct LUN-0 mode-01 request and reply to
`decode_saved_dcmi_power_reading`. The request begins with logical NetFn/LUN
and command bytes `b0 02`, and the reply begins with `b4 02` and completion.
Keep the pair alongside saved SDR, FRU and SEL from the same declared capture.
The reported timestamp is the device's power timestamp. Platform watts can
supplement a maintenance snapshot and the FRU fields still supply part identity.

`dcmi power reading` 与 `Client::dcmi_power_reading()` 向当前控制器发送一次直接的
`2c/02` 模式 01 请求。SDK 保留四个瓦数原字段、IPMI 时间戳原值、以毫秒计的采样周期及原始状态字节。
`measurement_active()` 为真时才使用瓦数。CLI 对可用读数沿用参考文本和整秒显示；测量不可用时只显示
状态。命令不支持或完成码失败时返回错误。仓外复盘可将保存的直接 LUN-0 模式 01 请求和回复交给
`decode_saved_dcmi_power_reading`，并与同一来源声明下的 SDR、FRU、SEL 一同保存。
功率时间戳是设备报告值，整机功率可作为盘点背景，部件身份仍来自 FRU 字段。

<a id="reported-power-limit"></a>

## Reported power limit / 报告的功率上限

`dcmi power get_limit` and `client.dcmi_power_limit()` query the current peer
with one Get Power Limit request (`2c/03`, data `dc 00 00`). The SDK reports
`Active(settings)` on completion `00` and `Inactive(Some(settings))` when
completion `80` includes the complete stored configuration. The settings
contain watts, correction time in milliseconds, sampling period in seconds,
the reported exception-action byte and the raw response data.
With `80` and only the `dc` group identifier, the SDK returns `Inactive(None)`
and the CLI marks the settings unavailable. Other completions and incomplete
settings are errors. [DCMI 1.5, Table 6-17](https://www.intel.com/content/dam/www/public/us/en/documents/technical-specifications/dcmi-v1-5-rev-spec.pdf#page=43)

`dcmi power get_limit` 与 `client.dcmi_power_limit()` 向当前对端发送一次
Get Power Limit（`2c/03`，数据 `dc 00 00`）。完成码 `00` 表示上限已生效，`80`
表示未激活。完整配置保留瓦数、校正时间（毫秒）、采样周期（秒）、例外动作编号及原始响应。
若 `80` 仅附组标识 `dc`，SDK 返回 `Inactive(None)`，CLI 显示配置不可用。
其他完成码和残缺配置报错。

## Measured boundaries and differences / 实测边界与差异

The capability and temperature checker records **34 actual CLI executions /
17 leaves per platform**.
Nine leaves match stdout, stderr, exit status and DCMI request sequences,
including normal text/`-c`, DCMI 1.5/1.1 capabilities, empty masks, skipped
entities, empty temperatures and two-page acquisition. The synthetic fixture
also models the reference's PICMG rejection followed by VSO discovery and its
read-only IPMB-address query; these initialization requests are not MoonBit
DCMI API calls.

能力和温度检查每平台记录 **34 次真实 CLI 执行、17 个叶项**。九项完整对照 stdout、stderr、退出码
和 DCMI 请求序列，覆盖正常文本/`-c`、DCMI 1.5/1.1 能力、空掩码、跳过实体、空温度和两页读取。
合成 fixture 还模拟参考先拒绝 PICMG、再发现 VSO 及只读 IPMB 地址查询；这些初始化请求不是
MoonBit DCMI API 调用。

Eight leaves retain explicit safety/output differences:

- Five capability failures/malformed responses: the reference may print earlier
  sections or read beyond supplied data; MoonBit rejects the acquisition without
  a partial report. Short and extra successful capability bytes are errors here.
- Three temperature boundaries: short data, an inconsistent count and a total
  changing between pages are rejected instead of reproducing unchecked reads or
  partial output.

八项保留明确的安全/输出差异：

- 五项能力失败或畸形响应：参考可能保留前段输出或越过返回数据读取；本库不输出部分报告并失败。
  成功能力响应的短数据和额外字节均报错。
- 三项温度边界：短数据、数量不一致及分页间总数变化均拒绝，不复制未检查读取或部分输出。

These are recorded in the [decision register](PARITY_DECISIONS.md), not approved
as full-parity exceptions. C22 remains **partial/divergent**. `oob_discover`,
`sensors`, configuration parameters, thermal policy,
enhanced power statistics, power limiting and all Node Manager commands remain absent. Other transports,
default privileges, retries and real-device behavior are unverified.

上述差异记录于[裁决汇总](PARITY_DECISIONS.md)，不是完整对齐的获准例外。C22 仍为
**部分实现/存在差异**。`oob_discover`、`sensors`、配置参数、热策略、
增强功率统计、功率限制及全部 Node Manager 命令仍未实现；其他传输、默认权限、重试及实机行为未验证。

## Reproduction / 复现

Build the [fixed unpatched reference](IPMITOOL_REFERENCE.md), then run:

构建[固定无补丁参考](IPMITOOL_REFERENCE.md)后执行：

```sh
moon test --target native --deny-warn
moon build cmd/moonipmi --target native --deny-warn
python3 tools/diagnostics_check.py --dcmi \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/dcmi-cli-comparison.json
```

The `--dcmi` checker runs only `dcmi discover` and `dcmi get_temp_reading` on
loopback. It also allows session housekeeping and reference discovery. The
report records both executable identities, exact arguments, stdout/stderr
bytes, exit codes, authenticated request traces and elapsed time. The workflow
at `3092964` included this comparison on Linux and macOS. The
[current offline workflow](QUICKSTART.md#offline-review) skips it.

`--dcmi` 检查器仅在回环接口上对照 `dcmi discover` 和 `dcmi get_temp_reading`，
另允许会话维护和参考程序的发现请求。报告记录双方程序身份、精确参数、stdout/stderr 字节、
退出码、认证请求轨迹和耗时。`3092964` 的工作流在 Linux 和 macOS 上均配置了此项对照，
[当前离线流程](QUICKSTART.md#offline-review)不运行该项。

Pinned sources: [DCMI requests, tables and rendering](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_dcmi.c),
[DCMI group and command identifiers](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/include/ipmitool/ipmi_dcmi.h),
[VITA initialization](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_vita.c).
