# SDR-backed sensor readings / 基于 SDR 的传感器读数

This is an **unreleased read-only subset**, not full ipmitool compatibility or a
hardware qualification. It uses the existing authenticated suite-17/User client.
No new native dependency, arbitrary command dispatch or hardware-control API is
introduced. Mooncakes 0.1.0 is unchanged; publication remains manual.

本功能是**未发布的只读子集**，不表示完整兼容 ipmitool 或通过实机认证。
继续使用套件 17/User 已认证客户端，不新增原生依赖、任意命令入口或硬件控制 API。
Mooncakes 0.1.0 未变，仍由维护者手动发布。

## Saved SDR captures / 已保存的 SDR 文件

`moonipmi [-c] sdr readraw <file>` accepts existing binary files of consecutive
five-byte headers and length-delimited record bodies, as written by
[ipmitool 1.8.19](https://github.com/ipmitool/ipmitool/blob/IPMITOOL_1_8_19/lib/ipmi_sdr.c#L4291-L4316).
Only record format `0x51` is accepted. The command requires a regular local
file, reads at most 4096 records, and never uses credentials or a BMC session.
It keeps file order, duplicate IDs and opaque payloads. Partial headers or
bodies fail without output. Text shows recognized names and stored FRU locator
fields. CSV contains ID, type and raw payload.
The pure SDK entry is `decode_sdr_capture`. Pass the native CLI to
`python3 tools/sdr_file_check.py` for a synthetic replay.

`moonipmi [options] sdr dump <new-file>` saves the central repository in the
same binary format. It takes up to 1024 records within the existing ten-second
read budget, using repository info, reservation and Get SDR only. It preserves
repository order, opaque records and the original ID, version, type and body.
The destination is created only after complete acquisition and serialization, with
owner-only permissions and a new pathname. A failed traversal leaves the
destination untouched. An empty repository produces a zero-byte capture.
Open the result offline with `sdr readraw`. In the SDK,
`encode_sdr_capture(records[:])` produces the bytes from decoded records,
including repeated occurrences in saved captures. [IPMI E7 §§33.12, 43](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=550)

`sdr dump <新文件>` 将中央仓库保存为同一种二进制格式。命令在十秒内最多读取 1024 条，
保留仓库顺序、原始记录头及不透明负载。完整取得数据后才创建仅所有者可访问的输出文件，
目标已存在时拒绝覆盖，遍历失败时不留下目标文件。空仓库保存为零字节文件。
可用 `sdr readraw` 离线查看，SDK 对应的编码入口为 `encode_sdr_capture(records[:])`。

`sdr dump` and `sdr device-dump` write the same plain `51h` record format.
Keep the producing command, the independently identified controller, and the
capture batch alongside each file, including when it is copied or renamed.
`sdr readraw` and `decode_sdr_capture` describe the stored records. Equal file
hashes establish byte equality. Leave the repository and controller origin
unknown when the acquisition context is missing.

`sdr dump` 与 `sdr device-dump` 都保存相同格式的原始 `51h` 记录。采集时另行记录
实际命令、独立确认的控制器和采集批次，复制或改名时保留这份关联。
`sdr readraw` 与 `decode_sdr_capture` 解析保存的记录。相同哈希只证明字节相同。
缺少采集上下文时，仓库类别与控制器来源保持未知。

For saved type-3 IDs the text view also decodes valid one-byte Latin-1 names
(§43.15), preserving the raw payload and suppressing controls. This does
not change names used to select live sensors or FRUs. It also displays
packed six-bit ASCII for stored Full, Compact, Event-Only and device
locator records (§§43.15–16). The count is in characters, not bytes, so
padding does not add spaces to a name. Only Full/Compact records also
accept zero padding up to a full 16-byte field. BCD Plus, Unicode
and reserved or ambiguous encodings remain raw. SDK:
`decode_sdr_latin1_name(type_length, raw)` and
`SdrRecord::stored_packed_ascii_name()`.

To print just the BCD Plus identifier from one saved sensor or locator SDR, run
`moonipmi sdr decode-bcd-name examples/sdr/bcd-plus-name.sdr`. The synthetic
sample prints `12:03`. Its ID field `45 21 0d 03` declares five characters in three
data bytes, starting with the low nibble. Decoding stops after the low nibble
of the final byte. The SDK entry is `SdrRecord::stored_bcd_plus_name()`.
For a record without a BCD Plus name the SDK returns `None` and the
command exits with status 1. The standard defines the character count and alphabet. OpenIPMI 2.0.36's
encoder and decoder provide the independent packing example.
[IPMI §43.15](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=582)
· [OpenIPMI string codec](https://github.com/cminyard/openipmi/blob/v2.0.36/utils/string.c#L70-L111)

`sdr decode-bcd-name <record-file>` 显示一条已保存 SDR 的 BCD Plus 名称。
长度按字符计，每字节从低半字节开始；奇数长度的末字节只贡献一个字符。

For stored Full and Compact sensor declarations, saved readings, thresholds,
hysteresis, event masks and sensor type replies count packed identifiers in
characters. ASCII6 and BCD Plus retain the encoded bytes. Padding to the fixed
16-byte field must be zero. These fields do not become live lookup keys.

读取保存的 Full、Compact 记录及读数、阈值、迟滞、事件掩码和类型回复时，压缩标识的长度按字符计。
六位 ASCII 和 BCD Plus 保留编码字节。固定 16 字节字段的填充必须为零，压缩标识不参与实时名称查询。

For a well-framed `0xC0` OEM record (Table 43-11), the text view separates
the recorded manufacturer field from opaque vendor bytes. Zero is reported
as unspecified; reserved high bits, the reserved ID and invalid sizes are
not treated as a known manufacturer. No registry or vendor decoder is used.
`SdrRecord::oem_envelope()` does not apply to other opaque types. Text and
CSV still preserve the complete raw record data.

`moonipmi [-c] sdr readraw <file>` 离线读取已有的 0x51 二进制 SDR 记录，最多 4096 条；
保留顺序、重复 ID 和未知记录，不需要凭据或设备。文本可显示保存的名称和 FRU 定位字段。
CSV 仅给出记录 ID、类型及原始负载。尾部短记录会拒绝整个文件。
离线文本可显示合法 type‑3 Latin‑1，及 Full、Compact、Event‑Only 和设备定位记录中的
压缩六位 ASCII；按声明字符数显示，填充不是名称，原始字节仍保留。不改变实时传感器/FRU 名称选择，
不猜测 BCD Plus、Unicode 或保留及歧义格式。
对合法 `0xC0` OEM 信封，离线视图只分开厂商字段和未解释载荷。零表示未指定，保留位/码
不推断厂家；其他类型及错误长度仍可看原始字节，不查询注册表或执行厂商逻辑。

To inspect the sharing declaration in one saved Compact Sensor SDR, run
`moonipmi sdr compact-sharing examples/sdr/shared-presence.sdr`. The
synthetic record reports a share count of 3, an alpha suffix starting at
offset 26, and an incrementing entity instance. The SDK equivalent is
`decode_sdr_record(bytes).stored_compact_sharing()`. It returns `None` for
other record types. For a Compact record it preserves a stored count or
offset of zero and the two-bit suffix code. Table 43-2 defines labels for
codes 0 and 1. The command displays the remaining codes numerically.
These are declarations in one record. Individual sensor names, instances
and readings require separate evidence. [IPMI Table 43-2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=562)

`sdr compact-sharing <record-file>` 查看单条 Compact SDR 保存的共享计数、
后缀类型及起始偏移、实体实例递增标志。原始零值按零显示，未定义后缀保留编码。

`sdr decode-calibration <file>` separately displays the stored calibration
and analog range fields of Full Sensor SDRs (IPMI Table 43-1). It preserves
signed factor fields, half-count tolerance, accuracy base and exponent,
direction and raw flags. The three optional nominal/normal values are
shown only if independently declared: zero is a value, not an absence.
The command does not calculate engineering values, apply dynamic or
reserved factors, read a sensor, or verify the declared accuracy. The SDK
entry is `SdrRecord::stored_calibration()`.

`sdr decode-calibration <file>` 离线显示 Full 模拟传感器记录的因子、半计数容差、精度基数/指数及
方向。三项可选标称/正常值各按自身标志显示，区分未声明与零。保留原字节，不使用动态或保留因子、
不换算工程值、不读取传感器，也不验证实际精度。

`sdr threshold-metadata <file>` shows the declarations in each saved Full
threshold SDR (IPMI Table 43-1). The comparison-status bits, read/set masks
and stored bytes describe different things. A fixed, command-unreadable
threshold uses the corresponding low mask bit for support. A writable
threshold byte is only an initialization value when both the initialization
flag and matching settable bit apply. Other bytes remain raw; they are not
zero or inferred active settings. This view does not read or set a sensor,
convert units, or take a declared comparison field as a current threshold
state. It reports the stored event control mode separately from the four
raw event mask bits (assert or deassert, going high or low) for each
threshold. Even when the flag bits coexist with a no-event mode, they
are not evidence of a current enablement, transition or notification.
SDK: `SdrRecord::stored_threshold_declarations()`.

`sdr threshold-metadata` 离线区分每条 Full 阈值 SDR 的比较状态字段声明、可读/可设掩码和存储值。
固定不可读阈值按对应位判断是否支持；可设阈值只有初始化标志和对应位均满足才是初始值。其余仅显示
原字节，不当成当前阈值或读数。事件控制模式与每个阈值的高/低方向、激活/解除掩码分别报告，
不当成现有启用、触发或消息送达。该入口不转换单位，也不读写传感器。

`sdr decode-reading <record-file> <request-file> <reply-file>` checks one
explicit saved Full or unshared Compact SDR against a saved logical LUN-0
Get Sensor Reading exchange (IPMI Table 35-15). Use the logical message
bytes only: NetFn/LUN, command and sensor number in the request;
NetFn/LUN, command, completion and payload in the reply. Do not include
transport addresses, checksums, sequence fields or packet framing.
The decoder checks headers and the requested number and accepts only
local BMC sensor metadata. By default it applies supported fixed factors
to an available Full analog threshold reading, not dynamic or OEM factors.
Unavailable, stopped scanning, omitted status and standard threshold
or discrete status bits are shown separately. Unknown event types and
reserved bits stay available in raw form. Matching headers and sensor
number do not establish common origin, live state or asset identity.
SDK: `decode_saved_sensor_reading(record, request, reply)`.

For a Full analog threshold sensor declared as standard dynamic `0x70`,
optionally append `<factors-request-file> <factors-reply-file>`.
Supply the separately saved Get Sensor Reading Factors logical exchange
(§§35.5, 36.2), with the same sensor and exact available raw sample in its
request. Both files are required. Neither a different sample nor the table's
next-reading field is followed or substituted. This adds no network fallback
or support for OEM factors. SDK: `SavedSensorReading::with_saved_factors()`.

`sdr decode-reading` 只核对一条保存的本地 Full/非共享 Compact SDR 与一对逻辑层阅读报文，不需要
设备地址、会话或传输校验字段；不信任同编号等同同来源。仅对有效标准 Full 模拟阈值读数用现有固定因子，
不查询动态/OEM 因子。标准 `0x70` 可以显式再提供一对已保存的因子报文，要求传感器号与原始样本完全一致；
不跟随下一样本字段。不可用、停扫、未给状态和已保存的状态位分开报告。

`sdr decode-thresholds <record-file> <request-file> <reply-file>` checks
one saved logical Get Sensor Thresholds reply against the stated local
Full or unshared Compact threshold SDR (IPMI §35.9). Its input files follow
the same logical-message rules as `decode-reading`. Each reported
threshold is determined by the reply mask, not by the SDR access
declaration. A returned zero can be a value; an unreported position
remains unavailable and its uninterpreted byte is shown. Even if a reply
and a fixed/no-access SDR appear inconsistent, the fields stay independent.
There is no conversion, fallback, configuration change, provenance or
measurement. SDK: `decode_saved_sensor_thresholds(record, request, reply)`.

`sdr decode-thresholds` 核对显式本地 SDR 与已存整条阈值请求响应。以回复掩码判断各值是否
报告，区分报告零和未报告；SDR 的读取声明单独显示，不因一侧缺失用另一侧填值。不访问或修改设备。

### Compare saved sensor types

Pass a local, unshared Full or Compact SDR and a saved direct LUN-0 Get
Sensor Type request and reply. The request selects the SDR's sensor number.
A successful reply reports a sensor type and a seven-bit event/reading type.
The command shows both code pairs, compares them, and retains the raw reply
event byte. Both a match and a difference exit successfully.

```sh
record=examples/sensor_hysteresis/outlet.sdr
sample=examples/sensor_type
moonipmi sdr decode-sensor-type "$record" "$sample/get.req" "$sample/match.rsp"
moonipmi sdr decode-sensor-type "$record" "$sample/get.req" "$sample/different.rsp"
```

The SDR declares Temperature / Threshold (`0x01/0x01`). The first reply
agrees. The second reports Entity Presence / Sensor-specific (`0x25/0x6f`).
The SDK function `decode_saved_sensor_type(record, request, reply)` exposes
the SDR sensor in `declared`, the reply in `reported`, and the comparison
through `matches_sdr()`. The caller supplies the file association. Establishing provenance
or interpreting an event requires independent evidence.
[IPMI v2.0 E7 §35.16, Table 35-17](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=498)

### Inspect saved event enables

Pass a local, unshared Full or Compact sensor SDR and a saved direct LUN-0
Get Sensor Event Enable exchange. The request selects the sensor number.
The reply supplies the scanning and event-message settings plus any
assertion and deassertion enable bytes, printed low byte first.

```sh
record=examples/sensor_hysteresis/outlet.sdr
sample=examples/sensor_event_enables
moonipmi sdr decode-event-enables "$record" "$sample/get.req" "$sample/masks.rsp"
moonipmi sdr decode-event-enables "$record" "$sample/get.req" "$sample/flags-only.rsp"
```

Both replies report scanning enabled and event messages disabled. The first
reports assertion bytes `0x01 0x02` and deassertion bytes `0x04 0x01`.
The second has a complete flags-only reply and displays `not reported` for
each mask. A supplied zero byte displays as `0x00`. The SDK function
`decode_saved_sensor_event_enables(record, request, reply)` preserves the
bytes in `reported.assertion_raw` and `reported.deassertion_raw`.
Use separate observations for asserted states, generated events and SEL entries. [IPMI v2.0 E7 §35.11, Table 35-11](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=489)

<a id="decode-saved-hysteresis"></a>

### Read saved threshold hysteresis

Pass a single local Full or unshared Compact threshold SDR to inspect its declaration.

```sh
moonipmi sdr decode-hysteresis examples/sensor_hysteresis/fixed-fan.sdr
```

The Compact example declares fixed hysteresis (`11b`). Its positive-going
magnitude is explicitly zero and its negative-going magnitude is five raw
counts. Only `11b` supplies count values from the SDR. A `00b` declaration
can mean no hysteresis or built-in, unspecified hysteresis. For `01b`
(readable) or `10b` (readable and settable), supply a saved exchange to
inspect reported counts. The SDK entry for a single record is
`decode_stored_sensor_hysteresis(record)`.
[Full SDR, Table 43-1](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=557) · [Compact SDR, Table 43-2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=563)

Use one local Full or unshared Compact threshold SDR that declares readable
hysteresis. Pass the SDR, request and reply as separate binary files.

```sh
moonipmi sdr decode-hysteresis examples/sensor_hysteresis/outlet.sdr \
  examples/sensor_hysteresis/get.req examples/sensor_hysteresis/get.rsp
```

The example matches SDR record `0x0003` and sensor `0x42`. The positive-going
magnitude is `0x03` raw counts and the negative-going magnitude is `0x07`.
A reported `0x00` means none or not applicable in that direction. The request
contains `10 25`, the sensor number and `ff`. The direct LUN-0 reply contains
`14 25`, the completion code and, on success, both counts in that order.
The reply has no sensor number, so the caller must supply the corresponding
capture. Matching the files does not establish device identity or current state.
The SDK entry is `decode_saved_sensor_hysteresis(record, request, reply)`.
[IPMI v2.0 rev. 1.1, Table 35-7](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=485)

`sdr compare-captures <before-file> <after-file>` compares two independent
saved captures without a session. It pairs identical complete binary rows
one-for-one, regardless of their order, and keeps every surplus duplicate
in its own capture order. Each unmatched row includes the full header and
body. Neither a shared record ID nor matching names imply device or asset
identity. Either invalid file prevents all output. The SDK entry is
`compare_sdr_captures`; `replay_capture_cli.py` also exercises the native CLI.

`sdr compare-captures <before-file> <after-file>` 不建立会话，逐字节核对两份独立 SDR 文件。
允许相同记录重新排序，未匹配的重复项按各自顺序保留完整头和记录体；不以 ID 或名称推断设备或资产身份，
任何一个文件不合法则不输出局部结果。

`sdr reassemble-device-record <file>` validates and reassembles exactly
one previously saved Get Device SDR exchange series (IPMI §35.3), without
making a reservation or sending any commands. The file uses a local
wrapper: four ASCII bytes `MDS1` followed by repeated pairs of the
six recorded request data bytes, a little-endian 16-bit reply byte count,
and the saved reply beginning with completion code. The wrapper is not a
transport format. Use one record selector throughout, reservation zero at
offset zero and one consistent nonzero reservation for continuations.
The decoder checks contiguous offsets, exact sizes and the stable
next-record field. A changed record, missing fragment, or trailing bytes
fails without partial output. Accepted inputs do not prove provenance or
that a live repository is unchanged. SDK: `decode_device_sdr_fragment_capture(bytes)`.

此入口只重组一条曾保存的 Device SDR。文件为本地 `MDS1` 封装，每段依次是 6 字节请求、
两字节小端回复长度，以及含完成码的回复。严格核对固定记录号、连续偏移、同一个非零续读预留号
和完整长度；任一段不一致不返回部分结果。它不预留或访问控制器，也不验证来源和现有仓库状态。

<a id="saved-device-sdr-chain"></a>

For a saved Device SDR inventory, supply 1–4096 MDS1 files in acquisition order.
Declare that the files came from the same device and batch when invoking the CLI:

```sh
moonipmi sdr reassemble-device-chain --same-device-and-batch first.mds1 second.mds1
```

After validating the entire chain, the command lists each record ID, next ID
and record type in order. A missing successor produces an error and leaves
stdout empty. The SDK takes the same declaration and files as `Bytes`:

```moonbit
let records = @ipmi.decode_device_sdr_capture_chain(
  [first_file, second_file], same_device_and_batch=true,
)
for entry in records {
  let original = entry.record.captured_bytes()
  println(original.length())
}
```

The first request uses selector zero to ask for the first record. Each later
request selects the previous reply's explicit next record ID and must return
that ID. The last reply must report `0xffff`. A missing successor, repeated ID
or extra file raises an error before any records are returned. Results retain
the original record bytes and order. MDS1 carries no device or batch identity.
Successful decoding establishes only these links in the supplied files.

CLI 与 SDK 均要求调用者明确声明 MDS1 文件来自同一设备、同一批次，并按采集顺序提供文件。首个请求须使用首条选择器
`0`，后续请求和返回的记录号须匹配上一条的 next-ID，末条须报告 `0xffff`。缺少后继、重复记录或多余文件均报错。
每条原始记录按顺序保留。设备归属和采集时间仍由调用者提供。

### Inspect one saved Device SDR Info report

From the SDK root, read one saved direct LUN-0 §35.2 request and its reply:

```sh
d=examples/device_sdr_count
moonipmi sdr decode-device-info "$d/records.req" "$d/two-zero-indicator.rsp"
```

The example reports 2 device SDR records, a sensor LUN mask of `0x01` and a
raw population change indicator of `0`. With `two.rsp` the indicator reads
`not reported`. Selector `1` counts records across the device. Selector `0`
or an omitted selector counts sensors on the addressed LUN. In either case,
mask bit *n* reports sensors on LUN *n*. The indicator is opaque. The files
alone cannot establish a time, device identity or inventory completeness.

<a id="compare-saved-device-sdr-info"></a>

### Compare two saved Device SDR Info reports

From the SDK root, supply the before and after logical request/reply pairs in order.
Both reports must use the same §35.2 count scope. The saved request determines whether
the count covers device SDR records or sensors on the addressed LUN. This reader
accepts direct LUN 0. The caller identifies the common device and LUN.

```sh
d=examples/device_sdr_count
moonipmi sdr compare-device-info --same-device-and-lun \
  "$d/records.req" "$d/two-zero-indicator.rsp" "$d/records.req" "$d/three.rsp"
```

This example reports counts 2 and 3. The first raw change indicator is 0 and
the second was not reported, so the indicators cannot be compared. When both
are present, the result states whether the unsigned values are equal or different.
It gives no ordering, elapsed time or guarantee that the sensor population stayed
the same. Mixed count scopes or a missing declaration fail before any report is printed.

<a id="saved-device-sdr-count"></a>

### Compare the reported count with a saved Device SDR chain

Run this example from the SDK root with the native CLI on your path. The packaged
files contain a synthetic §35.2 exchange and two §35.3 records in acquisition order.

```sh
d=examples/device_sdr_count
moonipmi sdr compare-device-count --same-device-and-batch \
  "$d/records.req" "$d/two.rsp" "$d/first.mds1" "$d/last.mds1"
```

The example prints 2 reported records, 2 saved records and `equal`. Substituting
`three.rsp` prints 3, 2 and `different`. Both comparisons exit successfully.
Equality concerns only the two counts. A difference alone cannot identify a missing
record or establish that the device changed.

Supply the saved direct LUN-0 logical request and reply as separate binary files.
In Table 35-2 the request selects the scope. `10 20 01` selects device records;
`10 20` and `10 20 00` select a sensor count for the addressed LUN. The reply starts
with `14 20`, then its completion code and payload. A reply alone cannot establish
the selector. A sensor count, a missing successor or an omitted same-batch
declaration yields an error and empty stdout. The caller supplies the device and
batch association for **all** files. The files cannot verify that association.

示例的两条 MDS1 记录按采集顺序提供。使用 `two.rsp` 时两项计数为 2 和 2，改用
`three.rsp` 时为 3 和 2。两种情况均完成了比较。计数差异无法判定缺少哪一条或设备是否变化；
所有文件的同设备、同批次归属均由调用者声明。

`sdr reassemble-repository-record <file> [raw]` instead inspects one saved
central repository Get SDR exchange series (`0A/23`, IPMI §33.12).
It uses a separate `MRS1` local wrapper with the same per-pair encoding
as `MDS1`. The first successful reply must contain a complete header.
The view distinguishes first, last and concrete selectors from the actual
returned record ID. Continuations require that actual ID, adjacent offsets,
a stable next ID and one nonzero reservation. A zero initial reservation
is allowed as specified; a recorded nonzero initial value must match every
continuation. A cancelled reservation, extra pair or truncated record fails
without output or retry. No reservation is made, next ID followed or
source verified. The optional final `raw` emits only the complete
version-`51h` record on stdout. Use it as an input to `sdr readraw`;
reported selectors and reply framing are not part of those bytes.
SDK: `decode_sdr_repository_fragment_capture(bytes)`.
The [pinned offline SDR comparison](IPMITOOL_REFERENCE.md#saved-sdr-reference)
rebuilds the three saved records byte for byte and reads the reference dump
through the normal local command, without a device or sensor read.

该入口仅从专用 `MRS1` 本地封装重组一条中心 SDR 仓库记录。首包需有完整头，区分首条/末条
选择器和真实记录号；续读遵循真实记录号、连续偏移、同一非零预留号及相同 next 字段。
取消预留、记录残缺或有额外段直接失败，不重试、不做新预留或访问控制器。
末尾添加 `raw` 时，仅输出完整 `51h` 记录字节，可供 `sdr readraw` 读取。

<a id="saved-central-sdr-chain"></a>

### Check a saved central SDR repository chain

From the SDK root, run the native CLI on the three synthetic MRS1 files in
acquisition order. These files use the two locator records and the presence
sensor from the packaged power-supply example.

```sh
d=examples/sdr_repository_chain
moonipmi sdr reassemble-repository-chain --same-repository-and-batch \
  "$d/first.mrs1" "$d/second.mrs1" "$d/last.mrs1"
```

The listing shows request selectors 0, 3, 2 and actual record IDs 1, 3, 2.
The last reply reports next ID `0xffff`. To produce an `sdr readraw` input,
add `--raw` immediately after the declaration and redirect stdout to a new file.
It contains the original record headers and bodies in that order.

Supply 1–4096 receipts. Under [IPMI §33.12](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=471),
the first request uses selector zero and each subsequent request selects the
preceding reply’s next ID. A standalone request for the last record may be valid
as a single receipt. Only a chain starting at the first selector and reaching a
reported end marker passes this check. An input error leaves stdout empty in
both modes. The caller declares a common repository and batch. Matching links
cannot verify file origin or establish an atomic snapshot.

The SDK returns the validated entries from
`decode_sdr_repository_capture_chain(captures, same_repository_and_batch=true)`.
Each entry retains its initial selector, next ID and `record.captured_bytes()`.

### Inspect one saved central repository report

```sh
moonipmi sdr decode-repository-info examples/sdr_repository_chain/full-overflow.rsp
```

This synthetic reply reports 259 records, a full repository and a set overflow
flag. The flag means an SDR could not be written for lack of space. The count
and flags alone cannot establish the completeness of an inventory.

Pass one direct LUN-0 logical reply beginning with `2c 20`, followed by the
completion code and repository data. The SDK entry is
`decode_saved_sdr_repository_info(bytes)`. Its `reported_free_space()` method
distinguishes full (`0000`), an exact byte count, at least 65534 bytes
(`fffe`) and unspecified space (`ffff`). Use `overflow_reported()` to read
bit 7 independently.

The addition and erase fields describe this repository's last addition and
last delete or clear. Each saved field is shown even when the corresponding
command support bit is clear. Both use the timestamp format in §37.1.
`0xffffffff` is invalid or unspecified, zero through `0x20000000` inclusive
are initialization-relative seconds, and later valid values are local epoch
seconds with no supplied UTC offset. ipmitool 1.8.19 gates its time display on
partial-add and delete support and prints a strict greater-than sign for
`fffe`. The saved summary uses the inclusive lower bound in Table 33-3.
[Repository Info, §33.9](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=468)
· [Timestamp format, §37](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=518)
· [ipmitool 1.8.19](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sdr.c#L4367-L4411)

### Inspect a saved central repository clock

From the SDK root, run:

```sh
moonipmi sdr decode-time examples/sdr_repository_chain/time.rsp
```

The example reports raw `0x65920080`, or 1704067200 seconds since 1970-01-01
in local time. Supply one direct LUN-0 logical Get SDR Repository Time reply
(`2c 28`, completion code, then four little-endian bytes on success).
Values through `0x20000000` inclusive are initialization-relative seconds.
`0xffffffff` is invalid or unspecified. The reply describes the repository
clock when read and carries no UTC offset or record addition/erase times.
The SDK returns the unsigned reading via `decode_saved_sdr_repository_time(reply)`.
[Get SDR Repository Time, §33.17](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=474) · [Timestamp format, §37](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=518)

### Compare the central repository count with a saved chain

From the SDK root, compare the packaged repository info reply with the three
MRS1 files in acquisition order:

```sh
d=examples/sdr_repository_chain
moonipmi sdr compare-repository-count --same-repository-and-batch \
  "$d/info.rsp" "$d/first.mrs1" "$d/second.mrs1" "$d/last.mrs1"
```

The example prints 3 reported records, 3 saved chain records and `equal`.
[IPMI §33.9, Table 33-3](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=468)
defines the repository count as a 16-bit little-endian field. The input is
a direct LUN-0 binary reply beginning with `2c 20`, followed by the completion
code and command data. The request has no selector, so no request file is needed.

A complete chain with a different count prints both numbers and `different`;
both comparison outcomes exit 0. A failed info reply reports its completion
code. A missing end record, an empty list or an omitted declaration leaves
stdout empty and exits 1. An empty list supplies no evidence of an end marker,
even if the report says zero. The caller supplies the repository and batch
association. Count equality proves neither common origin nor an atomic snapshot.
The SDK exposes the same two counts through
`compare_saved_sdr_repository_count(info_reply, captures, same_repository_and_batch=true)`.

`sdr decode-legacy-channel <file>` inspects one explicitly selected 16-byte
IPMI 1.0 BMC Message Channel Info record (version `0x01`, type `0x14`,
Table 43-10). This deprecated layout is not accepted by the normal `0x51`
capture reader. The view separates known protocol/LUN fields from reserved
encodings and retains the recorded interrupt bytes. It does not infer present
configuration, verify a channel or use a route. SDK:
`decode_sdr_legacy_channel_info(bytes)`.

`sdr decode-legacy-channel <file>` 独立解码一条版本 `0x01`、类型 `0x14` 的旧消息通道记录。
只显示历史协议/LUN 声明和原始中断字段，不改变 `0x51` 读取规则、不验证现有通道或选路。

## API and supported data / API 与支持范围

- `Client.sdr_repository_info()` reads version, count, free space, timestamps and
  operation flags. `Client.sdr_records(max_records=1024)` reserves the repository
  and retrieves each header/body in chunks of at most 16 bytes. The limit is
  configurable within 1..4096 records; the example uses 64.
- An empty repository returns an empty array. It is **never rebuilt**. A nonempty
  repository must advertise reservation support. Lost reservations, malformed
  chunks, changed next IDs, repeated IDs, count mismatches and limits fail the
  operation without returning a partial inventory. There is no automatic retry.
- `decode_sdr_record()` accepts the 0x51 record format. Unknown record types retain
  their bytes; `record.sensor()` returns `None` for them. Full (0x01) and Compact
  (0x02) records expose names, owner/channel/LUN, sensor number/type, entity ID,
  instance and logical-entity flag, event type and unit metadata.
  The parser accepts a fixed-length Full/Compact type-3 name field when the
  declared single-byte name is followed by zeros up to the standard 16-byte
  field size (§43.1/43.2). Padding stays in the record bytes, not the name;
  nonzero or structurally ambiguous trailing data is not interpreted.
- Printable ASCII ID strings are decoded; other encodings retain `raw_name` and
  `name_encoding`, with `name=None`. No guessed or lossy decoded name is returned.
- `sensor.read_support()` explains unsupported routing. `client.read_sensor(sensor)`
  reads one local BMC sensor (owner 0x20, channel 0, LUN 0). For a shared Compact
  record, pass a member returned by `record.sensor_instances()`.
- `client.read_sensor_thresholds(sensor)` reads Get Sensor Thresholds (`04/27`)
  with a strict seven-byte response, six raw settings and their readable mask.
  `sensor.linear_value(raw)` applies the shared linear conversion to a raw setting
  independently of current reading availability. No threshold-setting command is
  provided.
- `sensor.value(reading)` converts Full analog threshold sensors by applying the
  selected fixed linearization to `(M*x + B*10^Bexp)*10^Rexp`. This includes the
  identity function and codes 0x01–0x0B (logs, exponentials, reciprocal,
  powers and roots), with unsigned, one's complement and two's complement raw
  bytes, signed M/B and exponents. See [IPMI v2.0 rev. 1.1 E7 §§36.3, 43.1](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf).
  `sensor.engineering_value(raw)` provides the fixed conversion without an
  availability state; `sensor.linear_value(raw)` remains linear-only. Invalid
  domains, overflow and exponential underflow do not become readings. Compact,
  discrete and unavailable data do not invent values.
  `Client::read_dynamic_sensor_value()` retrieves the factors for one standard
  `0x70` reading.
- `sensor.state(reading)` returns the six threshold bits or the 15-bit discrete
  event mask. A missing status byte is not a healthy state; the optional high
  discrete byte defaults to zero. Unavailable and scanning-disabled results remain
  distinct. Disabling event messages alone does not invalidate a reading.
- `state.threshold_status()` groups threshold severity as `ok`, `nc`, `cr`, `nr`,
  while retaining the complete mask. `sensor.discrete_state_name(bit_offset)` names
  the defined generic discrete offsets plus common chassis-intrusion and
  power-supply events; unknown event types or offsets return `None`. A discrete mask is not overall health.
- `sensor.unit()` labels the assigned units in IPMI E7 Table 43-15, with
  independently encoded percentage, modifier and rate metadata. This labels
  the value without a scale conversion. Unknown or reserved encodings return
  `None` and keep their raw metadata. A CLI display can label these values
  as having an unknown unit rather than assigning a unit.

- 仓库信息接口读取版本、记录数、可用空间、时间戳和操作位；遍历先预留，再按最多 16 字节读取。
  默认最多 1024 条，可设为 1..4096；示例上限 64。空仓库返回空数组，**绝不重建**。
- 非空仓库必须声明支持预留。预留失效、片段畸形、next ID 改变、重复 ID、计数不符或超限均失败，
  不返回半份清单，也不自动重试。
- 解码 0x51 记录格式；未知记录类型保留原始内容，其 `sensor()` 返回 `None`。
  Full/Compact 提供名称、所有者/通道/LUN、编号/类型、实体/实例/逻辑实体位、事件类型和单位元数据。
- 名称只解码可打印 ASCII；其他编码保留原始字节及编码，名称返回 `None`，不猜测或有损转换。
- 每次读取一个 owner=0x20、channel=0、LUN=0 的本地传感器。共享 Compact 记录先用
  `record.sensor_instances()` 取得成员。
- `client.read_sensor_thresholds(sensor)` 通过 Get Sensor Thresholds（`04/27`）严格读取七字节响应，
  保留六项原始设置值及 readable 掩码；`sensor.linear_value(raw)` 在不依赖当前读数可用性的情况下
  复用线性换算。不提供阈值设置命令。
- Full 模拟阈值记录支持在 M/B 和指数换算后应用 0x00–0x0B 固定函数，并按无符号/反码/补码处理原始值。
  `engineering_value` 可单独换算；`linear_value` 仍只处理线性。无效定义域、溢出和指数下溢
  不会产生读数；Compact、离散及不可用内容不伪造模拟量。标准 `0x70` 单次读数的系数由
  `Client::read_dynamic_sensor_value()` 获取。
- 状态保留六位阈值或十五位离散掩码；缺少状态不等于正常，可选离散高字节缺失按零处理。
  不可用与停扫分开，只有事件消息关闭仍可读。阈值严重度保留完整掩码；通用离散偏移以及常见入侵、电源事件
  可查询名称，未知返回 `None`。离散状态不能直接等同整体健康。
- 单位标签覆盖 IPMI E7 表 43-15 已分配编码，并独立表示百分比、修饰和速率。仅标注，不缩放。
  未知/保留组合返回 `None`，保留原元数据；CLI 不猜单位。

After connecting to an explicitly authorised peer, a minimal application flow is:
连接明确授权的对端后，最小使用流程为：

```moonbit
let records = client.sdr_records(max_records=1024)
for record in records {
  if record.sensor() is Some(sensor) {
    if sensor.read_support() is None {
      let reading = client.read_sensor(sensor)
      let value = sensor.value(reading)
      let state = sensor.state(reading)
      let unit = sensor.unit()
      // Store/display the enums and optional unit without replacing missing values.
    }
  }
}
```

Use the existing `defer client.abort()` and explicit `client.close()` lifecycle.
Each exchange has its configured timeout; apply an outer async timeout if an
entire traversal needs a tighter deadline. A reservation is not a hardware write,
but it is transient repository state and may be invalidated by another client.
Do not silently rerun an inconsistent snapshot.

沿用 `defer client.abort()` 与显式 `client.close()`。每次交换有既定超时；若需限制整次遍历，
请另加外层 async 超时。预留不写硬件配置，但属于临时仓库状态，可能被其他客户端取消；
不应静默重跑不一致的快照。

## Look up a named local sensor / 按名查看本地传感器

`sdr get "PSU 1 presence"` selects an exact, case-sensitive SDR name, then
reads one local Compact discrete sensor. Ordinary stored names use the first
match in repository order.
Text shows its raw reading and asserted states; CSV includes its status and
entity. Disabled and unavailable readings do not reuse old asserted bits.
Missing status bytes remain missing, and unknown asserted offsets preserve
the full numeric mask. A missing name reports a diagnostic and exits 0.

`sdr get`, the other named SDR diagnostics, `sensor get` and `sensor reading`
use the SDK's 1024-record limit and a ten-second overall timeout. They read
the complete repository chain before polling a sensor. A higher advertised
count fails at the repository info step. List commands retain the 64-record
limit. ipmitool 1.8.19 searches incrementally and can stop at an early match.

Only printable ASCII names are selectable. A valid BCD Plus, packed six-bit
ASCII, non-ASCII Latin-1 or absent identifier can precede a match. Its
display text never becomes a lookup key. `sdr get` does not query live event
enables or event status. Its detailed output covers a subset of ipmitool's
verbose fields.

按完整名称选择一条记录，区分大小写。普通名称按仓库顺序取第一个同名记录。
每次只读取一个本地 Compact 离散传感器；
停采、无有效读数或缺少状态字节时，不沿用旧状态。无法解释的断言偏移保留完整掩码。
无同名项时输出诊断并退出 0；不查询事件使能或推断部件身份。

`sdr get`、其他按名 SDR 诊断、`sensor get` 和 `sensor reading` 使用 SDK 默认的
1024 条上限，整体时限仍为 10 秒。仓库报告超过上限时只查询仓库信息就报错。
即使目标靠前，也先验证整条记录链，再读取传感器。ipmitool 可在找到目标后提前停止。
清单命令仍限 64 条。查询只匹配可打印的 ASCII 名称。前面的合法 BCD Plus、
六位压缩 ASCII、含非 ASCII 字符的 Latin-1 或无名称记录不会阻断查找，也不以显示文本参与匹配。

Run `python3 tools/sdr_read_check.py` to replay the synthetic cases. With a
[pinned profile](IPMITOOL_REFERENCE.md), add `--reference-profile <profile.json>`
to check the 64th, 65th and 1024th records, duplicate names and mixed identifiers
against ipmitool 1.8.19 in memory. Empty and over-limit cases run only on
moonipmi.

运行 `python3 tools/sdr_read_check.py` 可离线回放。已有固定参考构建时，加上
`--reference-profile <profile.json>` 即可在内存中对照第 64、65、1024 条记录、重名与混合编码。
空仓库和超限样本只运行 moonipmi。

Copy a shared Compact member name from the inventory, for example
`sdr get "Bay AA"`. The command resolves the name using
`SdrRecord::sensor_instances()`, then reads the selected member's number.
The entity and status describe that member of the original SDR. If two
declarations produce the same exact member name, including a collision with
an ordinary stored name, the command reports both SDR record IDs and exits
with an error before sending a sensor read. The fixed ipmitool 1.8.19
lookup compares stored names, so the synthetic derived `Bay AA` lookup
reports a missing sensor on that reference. [E7 Table 43-2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=562)
· [Fixed lookup source](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sdr.c#L3877)

共享 Compact 成员可直接复制清单里的名称，例如 `sdr get "Bay AA"`。命令按
`SdrRecord::sensor_instances()` 解析，然后只读取原记录中该成员的编号并显示它的实体和状态。
两个声明产生完全同名的成员时，包括与普通存储名称相同的情况，会在读数前报告两条 SDR 记录编号并退出。
固定 ipmitool 1.8.19 按存储名称查找，同一合成夹具中的衍生名称 `Bay AA` 查找失败。

For a local Full analog threshold sensor, `sdr get "Outlet Temp"` prints the
converted reading and its threshold status. Text prints a nonnegative tolerance
only for linear records; fixed formulas do not reuse the linear tolerance.
CSV also uses the SDR's static normal range, readable thresholds and sensor
range. A present metadata value whose formula is undefined prints `na`;
an unavailable or invalid reading is not a healthy status. This adds no live
threshold query: only one Get Sensor Reading is sent. Unsupported routing or
conversion remains an error. Unavailable or disabled values stay empty in
CSV, and a missing comparison byte does not imply `ok`.

同一命令也支持本地 Full 模拟阈值传感器；详细文本只显示线性容差。CSV 的范围与阈值从 SDR 换算，只发一次读数，不另查询当前阈值。缺失比较字节或无法换算读数均不记为正常。

For a named Event-Only record, `sdr get "PSU Alarm"` displays its stored name,
sensor number, entity and sensor type. Entity IDs and instances are numeric,
with labels for Power Supply and Disk or Disk Bay. The command reads
only the SDR repository and displays the same detail text with `-c`, as in
ipmitool 1.8.19. Use `-c sdr elist event` for CSV. Among ordinary stored
names, the first exact match wins if a later Full or Compact record has the same name.

按名查看 Event-Only 记录时，只从 SDR 读取已保存的名称、编号、实体与传感器类型。
实体 ID 和实例以数字表示，电源和磁盘槽位附带名称。`-c` 仍显示详情文本。
导出 CSV 可用 `-c sdr elist event`。普通存储名称同名时，以第一个匹配的记录为准。

`sdr get "PSU inventory"` can also display a standard local logical FRU
locator by exact printable ASCII name. It reports the stored FRU ID, entity,
address, channel, LUN and bus, device type and modifier, and OEM byte. Duplicate names choose
the first record in repository order. Both plain and `-c` invocations show
detail text. This reads only the SDR repository, so the output identifies the
locator without establishing the asset currently installed. Physical and
nonlocal locators are outside this command's supported scope.

`sdr get "PSU inventory"` 也可按完整名称查看标准本地逻辑 FRU 定位符。输出记录中的
FRU ID、实体、地址、通道、LUN 和总线、设备类型与修饰码，以及 OEM 字节。同名时取仓库中
第一条，带 `-c` 仍显示详情文本。操作只读取 SDR 仓库，结果说明定位记录，现装资产需单独确认。
物理或非本地定位符不在此入口的支持范围。

`sdr hysteresis <name>` explicitly reads only one local unshared Full or
Compact threshold sensor's advertised hysteresis. The first exact name wins.
Fixed values come from the SDR; an unadvertised value is not guessed. A
readable capability uses one Get Sensor Hysteresis request (`04/25`), without
a sensor reading or any setter. The result retains positive and negative raw
counts; zero is the protocol's none/not-applicable value. See
[IPMI v2.0 rev. 1.1 E7 §35.7](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf).
SDK entry: `Client::read_sensor_hysteresis(record)`. Synthetic CLI:
`python3 tools/sensor_hysteresis_check.py`.

`sdr hysteresis <name>` 只处理首个同名且为本地非共享的 Full/Compact 阈值传感器。
固定值来自 SDR；未声明不猜测；声明可读才发一次 Get，不读取测量值或改变设置。
结果为正向和负向原始计数，零按协议表示无或不适用。

`sdr event-enables <name>` sends one read-only Get Sensor Event Enable
(`04/29`) after selecting the first exact local unshared Full/Compact sensor
record. It displays the event-message and sensor-scanning flags independently,
then the received assertion/deassertion bytes from low to high. Short valid
replies keep absent bytes missing instead of supplying zero. These are
enable settings, not live event assertions or health. No setter or event
re-arm is invoked. SDK entry: `Client::read_sensor_event_enables(record)`.
Use `python3 tools/sensor_event_enables_check.py` for a synthetic CLI replay.

`sdr event-enables <name>` 只读事件发送、测量扫描开关和实际返回的掩码字节。
未返回的字节不填零，也不会把设置当成已发生的事件、健康状态或修改任何开关。

`sdr event-status <name>` uses Get Sensor Event Status (`04/2B`). The SDR's
re-arm capability distinguishes present status from event latches. Optional
bytes are preserved only as reported, and the CLI does not interpret masks
when the controller marks state unavailable. The SDK retains those raw bytes
along with `state_available`. This command does not re-arm, clear, or change
events. Replay via `python3 tools/sensor_event_status_check.py`.

`sdr event-status <name>` 只读事件状态。SDR 的重置方式区分当前和闩锁状态；
控制器报告状态不可用时，CLI 不解释掩码，SDK 则保留原始字节及可用标志。不清除或重置事件。

`sdr decode-event-status <record-file> <request-file> <reply-file>`
separately checks one saved direct logical exchange against a local
unshared Full/Compact SDR (§35.13). It labels the declared automatic/
manual re-arm modes without assuming when a condition held. The reply's
availability, scanning and event-message flags are independent. Retained
masks are raw, and omitted bytes are not zero; unavailable state does not
become an assertion. No live query, event re-arm, origin or freshness claim.
SDK: `decode_saved_sensor_event_status(record, request, reply)`.

`sdr decode-event-status` 仅读已存报文对和显式 SDR；区分声明的自动/手工重新武装模式与回复
的可用、扫描和事件标志。掩码保留原字节，缺字节不填零，不把不可用当作事件发生或访问设备。

`sdr sensor-type <name>` uses the optional Get Sensor Type (`04/2F`)
for the first exact local unshared sensor. It compares the controller-reported
sensor and event types with the stored SDR values. Raw reserved bits remain
available; they are not mixed into the event type code. Unsupported reads
do not fall back to a guessed live type. SDK: `Client::read_sensor_type(record)`.
Synthetic CLI: `python3 tools/sensor_type_check.py`.

`sdr sensor-type <name>` 可分别查看控制器报告和 SDR 保存的类型，报告差异，
不覆盖任何一方，也不把未支持的读取当成现场类型。

`sdr factors <name> <0..255>` reads one explicit raw byte's factors from a
local, standard Full analog sensor with Get Sensor Reading Factors
(`04/23`). It reports signed M/B and exponents, raw tolerance/accuracy fields
and the device's next-reading byte separately. The latter is not followed.
No actual reading is taken, and the command does not infer that the returned
row applies beyond the requested sample. SDK: `Client::read_sensor_reading_factors()`.
Synthetic CLI: `python3 tools/sensor_factors_check.py`.

`sdr factors <name> <0..255>` 仅查看明确指定原始字节对应的控制器系数；
报告 M/B、指数、容差和精度的原始字段，不读取实时测量值、不遍历系数表或自动换算。

`sdr dynamic-value <name>` explicitly selects one local Full analog threshold
sensor using standard dynamic conversion code `0x70`. It reads the sensor
once and only requests factors for that actual byte if the reading is
available and scanning is enabled. Those factors use the linear scaling
formula without a second linearization. It does not follow the next-reading
byte or fall back to the SDR's nominal factors. Bulk listings use fixed
conversion. The SDK entry is `Client::read_dynamic_sensor_value(record)`.
Reproduce the synthetic CLI cases with `python3 tools/sensor_dynamic_check.py`.

`sdr dynamic-value <name>` 显式选定本地标准 0x70 模拟阈值传感器；
只有得到可用读数才请求对应的系数，不扫描系数表、不套用 SDR 的标称系数。
批量清单使用固定换算。

`sdr dynamic-thresholds <name>` shows thresholds in engineering units for a
standard local Full analog `0x70` sensor. Fixed values come from the SDR;
readable values use one `04/27` response. Unreported settings stay absent.
The CLI requests `04/23` once per distinct reported raw byte (at most six),
does not follow the next-reading byte, and shows the original raw byte beside
the converted setting. It does not take a live sensor measurement, switch to
another source or write thresholds. Malformed responses and completion errors
fail before output rather than silently mixing sources. SDK:
`Client::read_dynamic_sensor_thresholds(record)`; in-memory verification:
`python3 tools/sensor_dynamic_thresholds_check.py`.

`sdr dynamic-thresholds <name>` 用于显示标准本地 Full 模拟 `0x70` 传感器的阈值工程量。
固定阈值从 SDR 取，可读阈值最多查询一次 `04/27`；只为报告的不同原始字节查询系数，最多六次。
不跟随 next-reading，不读取实时测量值，不写入，不切换阈值来源；同时显示原始字节与工程量。

`sdr thresholds <name>` explicitly reports the six raw threshold fields of
one local Full sensor. Fixed thresholds come from the SDR according to its
mask. Readable thresholds come from exactly one `04/27` query and its returned
mask. Unadvertised thresholds and mask omissions are not substituted by zeros.
There is no setter, measurement or conversion in this view. SDK:
`Client::read_advertised_sensor_thresholds(record)`; synthetic CLI:
`python3 tools/sensor_threshold_source_check.py`.

`sdr thresholds <name>` 根据声明来源读取一个本地 Full 阈值传感器；
固定值从 SDR 中取，可读值只发一次 Get，按对应掩码区分缺项与零值。不会设置、测量或换算。

`sensor get <name>` combines one named local Full analog threshold reading
and the same declared-source raw thresholds, or one Compact discrete reading
without a threshold query. Known Compact presence layouts include a separate
classification which preserves unknown, disabled and conflicting states. It is text-only, supports one
case-sensitive exact name, and stops at the first matching SDR. No fallback
for metadata, foreign, shared, or unsupported sensors. On required read or
parse failure it sends no partial display. It does not set thresholds or
claim ipmitool's full verbose output. Validate with
`python3 tools/sensor_get_check.py`.

`sensor get <name>` 只读一个精确命名的本地 Full 模拟阈值或 Compact 离散传感器。Full 按规则取
原始阈值，Compact 不查阈值；已识别的在位布局会单列明确状态，不将未知当空槽。不跳过不支持的
同名项、不设置阈值；必要读取失败不输出半份结果。这不是完整参考 verbose 对齐。

The typed Get Sensor Reading and Get Sensor Thresholds encoders and
client reject the reserved sensor number `FFh` before sending (IPMI
§35.9 and §35.14). This does not prevent raw inspection of a saved SDR.

类型化的传感器读数及阈值读取在发送前均拒绝保留的 `FFh`，不影响查看保存的原始 SDR。

`sdr allocation` reads the basic repository flags first. If supported, it
reads optional allocation information via `0A/21` without loading records
or reserving the repository. Counts are reported in allocation units, with
unspecified total units or unit size distinct from zero free units.
`sdr info` is unchanged and still only reads basic information. SDK:
`Client::sdr_repository_allocation()`; synthetic CLI:
`python3 tools/sdr_allocation_check.py`.

`sdr allocation` 先读取仓库基本信息，仅在声明支持时读分配信息，不查询记录、不预留仓库。
总单位数或单位大小未指定，不等同于剩余单位为零。普通 `sdr info` 行为不变。

`sdr time get` issues only Get SDR Repository Time (`0A/28`, §33.17).
It reports the raw seconds and whether they are relative, Unix seconds,
or unspecified. It does not display an invented date, substitute the SEL
clock, or change either clock. On a controller that does not implement
this command, the completion error is reported. SDK: `Client::sdr_clock_time()`;
synthetic CLI: `python3 tools/sdr_clock_check.py`.

`sdr time get` 只读取 SDR 仓库时钟，保留秒数原值，并区分相对时间、Unix 秒数和未指定。
它不会换算成猜测的日期，不读取 SEL 来替代，也不设置时钟；若设备不支持该命令，则报告其完成码。

`sdr device-info [sensors|records]` is a separate, direct Get Device SDR
Info (`04/20`, §35.2). With no argument or with `sensors` it reports the
sensor count of addressed LUN 0. `records` explicitly requests the device's
total number of SDR records. A list of reported LUNs describes the device;
it does not trigger further requests. For dynamic populations the returned
change indicator is left raw (it may be a counter or a timestamp). It does
not fetch Device SDR records or perform discovery, bridging or fallback.
SDK: `Client::device_sdr_info(scope)`; synthetic CLI:
`python3 tools/device_sdr_info_check.py`.

`sdr device-info` 只向当前设备发一次 Get。默认或指定 `sensors` 时读取 LUN 0
的传感器数，`records` 请求设备 SDR 记录总数。列出的 LUN 不再逐个查询；动态传感器
群的变更标记保留原值，不猜测是计数还是时间。不会发现设备、桥接或读取 Device SDR 记录。

`sdr device-record <first|1..65534>` sends one direct Get Device SDR
(`04/21`, §35.3) for the chosen entire record, without a reservation. It
shows the returned ID, next-ID marker, type, and raw record body. A concrete
selector must match the returned ID. Unsupported whole reads, changed records
and invalid replies fail without partial output; there is no retry, automatic
traversal, fragmented read, measurement, or alternative route.
SDK: `Client::device_sdr_record(id)` (use 0 for first);
synthetic CLI: `python3 tools/device_sdr_record_check.py`.

`sdr device-record` 只向当前设备读取明确指定的一条完整记录，可用 `first` 选首条。
显示返回 ID、下一条标记、记录类型和原始记录体，指定 ID 时校验相符。
不支持整条读取、记录变化或回包无效时不输出半条记录，不重试、不遍历、不分片、
不预留、不读传感器，也不改用其他路径。

`sdr device-dump <new-file>` captures the Device SDRs of the addressed target
as raw `51h` records in next-record order. It checks the Device SDR declaration
in Get Device ID and requests the device's record count explicitly. A nonempty
capture uses Reserve Device SDR Repository (`04/22`) and chunks of at most
16 bytes. The five-byte header request uses reservation zero. Each
continuation uses the reservation and the record ID returned in the header.
Before saving, the client checks the terminating ID, count, and the final
Device SDR Info, including any raw population indicator. The CLI uses its
existing ten-second acquisition limit. A zero count produces an empty file
without a reservation or record request. A read failure leaves the output
path untouched. An existing file is preserved. The SDK entry point is
`Client::device_sdr_records()`. Read the resulting file with `sdr readraw`.
[IPMI E7 §§35.2–35.4](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=481)

`sdr device-dump <新文件>` 按下一条 ID 顺序采集当前目标的原始 `51h` Device SDR。
先检查 Get Device ID 的 Device SDR 声明，再显式查询设备记录总数。非空仓库使用
`04/22` 获得分段读取所需的预留 ID。首个五字节头使用零预留号，后续每段最多 16 字节，
使用预留号及头部返回的实际记录 ID。保存前核对结束标记、记录数和最后一次 Device SDR Info，
包括原始群体变化标记。CLI 沿用十秒总时限。零条记录成功生成空文件，直接跳过预留和记录读取。
读取失败不生成文件，已有文件保留。SDK 入口为 `Client::device_sdr_records()`，用
`sdr readraw` 离线查看结果。

Run `python3 tools/device_sdr_dump_check.py` to replay one target in memory.
On the same synthetic records, the pinned ipmitool 1.8.19 `sdr dump` selected
Device SDRs and produced the same bytes. Its header-read failure case
published the prefix with a successful exit. MoonIPMI requires the advertised
complete chain before publication.

`sdr repository-header <first|last|1..65534>` instead inspects the **central
SDR repository**. It checks repository info first and, if nonempty, uses Get
SDR (`0A/23`, §33.12) at offset zero for exactly five header bytes. The
returned record ID, next-ID marker, record version/type and advertised body
length are displayed. The body is not fetched; no reservation, traversal,
fallback or snapshot consistency is implied. SDK:
`Client::sdr_repository_header(id)` (0 for first, 65535 for last); synthetic CLI:
`python3 tools/sdr_repository_header_check.py`.

`sdr repository-header` 查询的是中央仓库而非 Device SDR。先读取仓库信息，
非空时只读指定记录的五字节头，输出记录 ID、下一条标记、版本/类型和声明的记录体长度。
不预留、遍历、回退或读取记录体，也不把此结果视为仓库快照。

## Restricted SDR and sensor CLI / 受限 SDR 与传感器 CLI

`SdrSensor::entity_presence(reading)` classifies an already obtained
generic Availability (`0x08`) or sensor-specific Entity Presence
(`0x25/0x6F`) reading. Their present/absent bits have opposite order.
Unavailable, scanning disabled, missing status, zero, conflicting bits,
and bits outside the known layout are distinct from explicitly absent.
The sensor-specific “entity disabled” bit is also retained independently.
No new reading or asset lookup is performed. Enabled/disabled-only
readings (`0x09`) are not classified as presence.

`SdrSensor::entity_presence(reading)` 仅分类已取得的两种标准在位读数，正确区分两种相反的
在位/缺席位序。读数不可用、停扫、缺失状态、零掩码、互相冲突或未知的位不等同于空槽；
实体禁用也独立保留。不额外读取或查询资产，不把单独的启用/禁用码当作在位证据。

`SdrRecord::fru_locator()` decodes stored type `0x11` FRU Device Locator data.
It distinguishes a logical ID from a physical address and keeps unreadable
names raw. `SdrFruLocator::channel()` reads the high nibble of the recorded
channel byte. [IPMI v2.0 E7 §43.8](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=571)

`sdr readraw` text shows the stored access address byte, channel, access LUN,
and logical FRU ID for FRU Device Locators that declare logical device type
`0x10` and a nonreserved ID. Compare those fields
within a capture when the device-relative slot, name or FRU ID is reused.
`Local FRU ID` identifies the supported direct subset. Other eligible records
show `Recorded FRU ID`. The fields describe the locator in this repository.
File origins and historical SEL associations require independent evidence.
CSV continues to preserve the raw record data.

`SdrRecord::fru_locator()` 解析保存的标准 `0x11` 定位记录，区分逻辑 ID 和物理地址，
不可读名称保留原始数据。`SdrFruLocator::channel()` 从通道字节的高四位读取记录值。
`sdr readraw` 文本显示设备类型为 `0x10`、ID 非保留值的逻辑 FRU 定位记录中的
访问地址、通道、LUN 和 FRU ID。
同一份采集中槽号、名称或 FRU ID 重复时，可以用这些字段区分记录。`Local FRU ID` 表示
受支持的直连子集，其余符合上述条件的记录显示 `Recorded FRU ID`。文件来源与历史事件归属
仍需独立证据。CSV 保留原始数据。

`group_local_fru_locators(records[:])` groups strict standard direct/local
locators by the advertised logical FRU ID within **one controller's one
capture**. Group order is first-seen. Each group retains every source record
ID and locator, including repeats and different entity declarations. Filter
by the intended entity when appropriate. This groups addresses only; it
never merges captures, proves physical identity, or contacts the controller.

`group_local_fru_locators` 只在由调用者分好的同一控制器、同一期快照内按声明的本地逻辑 FRU ID
分组，保留每条来源、重复及不同实体声明。这不表示物理部件相同，也不访问设备。

For a saved system-relative Entity Association SDR (type `0x08`, §43.4),
`sdr readraw` can also show its container, member list or ranges, and
the recorded link/presence policy flags. It does not resolve linked records,
expand ranges into live identities, read presence, or infer event/asset
ownership. SDK: `SdrRecord::system_entity_association()`.

Type `0x09` (§43.5) can contain both system-relative and device-relative
instances. Its optional annotations preserve the recorded address byte and
channel byte at each endpoint without resolving them to a controller,
normalizing ambiguous zeroes, or assuming two identical instance numbers
denote the same entity. Range endpoints are displayed as recorded, not
expanded or used to choose a route. Invalid associations stay raw in
either format. SDK: `SdrRecord::addressed_entity_association()`.

保存的 `0x08` 系统相对实体关系记录可显示容器、成员或范围及记录内标志；
不合并链接、不据此推断在位或事件归属。`0x09` 可包含不同作用域的实例，输出每个端点的
地址及通道原字节，不将同实例号合并、不替代未明的零值、不展开范围或选路由。异常记录仍保留原字节。

`SdrRecord::mc_locator()` reads stored Management Controller Locator
metadata (`0x12`, §43.9). The offline text view identifies the recorded
channel and raw address, entity, raw power/initialization flags, and
declared capabilities. “SDR access” does not distinguish a central
repository from Device SDRs by itself. It is not a verification of the
device's presence, privileges, or behavior and does not follow the address.

`SdrRecord::mc_locator()` 解析已保存的 `0x12` 管理控制器定位记录；离线文本只显示
记录中的地址、通道、实体、原始初始化标志及声明能力。不据此判定设备在位、权限或真实行为，
也不访问该地址或初始化设备。

`SdrRecord::generic_locator()` decodes saved Generic Device Locators
(`0x10`, §43.7). The offline view distinguishes a seven-bit device address
from its original byte (whose low bit belongs to the channel), and reports
the extra-address count, not a list of addresses. The LUN, bus and entity
are descriptive metadata. No I²C or IPMB access is performed.

保存的 `0x10` 通用设备定位记录会区分七位地址和带通道高位的原字节，并显示额外地址个数，
不展开地址；LUN、总线和实体仅作说明，不访问 I²C 或 IPMB。

`SdrRecord::event_only_sensor()` decodes saved Event-Only metadata
(`0x03`, §43.3). The offline view distinguishes IPMB owners from
system software owners and reports the stored type codes, entity, and
sharing fields without assigning member names or interpreting a current
sensor value. It does not query the owner or pair this record with past SEL
events. Malformed records still appear as raw bytes.

保存的 `0x03` 事件专用记录可显示记录中的 IPMB 或系统软件所有者、类型、实体及共享字段。
不扩展共享名称、不读传感器或查询所有者，也不据此自动关联历史 SEL。异常内容仍显示原字节。

`SdrRecord::mc_confirmation()` decodes the stored identity fields in
Management Controller Confirmation records (`0x13`, §43.10). The offline
view distinguishes unspecified values from “ignore for comparison” sentinels.
The GUID is shown only as stored raw bytes (all zero means unspecified),
and reserved or invalid version codes are not presented as real versions.
It does not verify a current controller, perform discovery, or follow the
stored address.

保存的 `0x13` 管理控制器确认记录仅显示当时记录的身份字段。区分未指定与比较时忽略，
GUID 仅保留原始字节；异常版本码不解释成有效版本。不据此确认当前设备、发现或访问地址。

`cmd/moonipmi` supports `sdr info`, `sdr list [all|full|compact|event]`,
`sdr elist [all|full|compact|event|fru|mcloc|generic]`, `sdr type [name]`, `sdr entity <id>[.<instance>]`, `sdr get <name>`, `sensor list` and `sensor reading <id>...`. `sdr info` uses one repository-info request and
prints all reference fields, including free-space sentinels, operation flags and
capability-dependent timestamps. List commands validate up to 64 repository records
and acquire the selected readings before writing output, within a 10-second overall
acquisition limit. Repository, routing or conversion failures produce no partial
inventory. Full/Compact sensor reads require local owner `0x20`, channel 0/LUN 0,
printable ASCII names and known units. The SDR list views
use fixed conversion. `sensor list` also supports standard `0x70` Full analog
threshold sensors.

`sdr list` selects Full and Compact sensors in repository order and uses CSV
by default. It skips other record types after the validated repository
traversal. Explicit `sdr list all` retains the legacy CSV view for a
repository containing only Full or Compact sensors. Use `sdr elist all`
to include Event-Only and device locator metadata.

`sdr list full` selects type `0x01` and `sdr list compact` selects type `0x02`.
Both read only matching sensors in repository order, print the short text table
by default and use CSV with `-c`. No matching records yields no output. An
unavailable Compact sensor shows `Not Readable` in text and a discrete sensor
shows `No Reading` in CSV. Unrecognized event masks without any known labels
retain a numeric fallback.

`sdr elist` lists Full and Compact sensors in repository order, skipping other
record types. `full` or `compact` selects one type. The extended table shows the
hexadecimal sensor number, lower/upper threshold status and entity. For analog
readings the final column shows the value and unit, limited to 15 characters.
For discrete readings it lists asserted events and is empty when none are asserted.

Use `sdr elist all` to export Full, Compact, Event-Only and standard device locator
records in repository order. Only Full and Compact sensors need a reading. Text
identifies generic device addresses, logical or physical FRUs, and static or dynamic
management controllers. With `-c`, each locator row contains its name, `00h`,
status and entity ID/instance. The locator has status `ok` for a management
controller and `ns` for a generic device or FRU. These fields come from the SDR;
the command never reads the located device. Entity associations produce no row.
An empty repository produces no rows and exits successfully.

In `sdr elist all`, `sdr entity` and named `sdr type`, a local Get Sensor Reading
reply containing only completion `CBh` keeps the sensor row and the rest of the
inventory in repository order. The sensor reports `ns` and no value. The
completion describes the requested sensor or data. Physical presence and FRU
identity require their own evidence. Other failure completions, `CBh` with a
payload, malformed readings, and repository or transport failures prevent
inventory output for unshared records. `sdr list`, plain `sdr elist`,
`sdr elist full` and `sdr elist compact` require successful completions
for unshared records.
[IPMI E7 completion codes](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=70)

在 `sdr elist all`、`sdr entity` 和指定类型的 `sdr type` 中，本地读数回复只有完成码
`CBh` 时，仍按仓库顺序保留该传感器及其他清单项。该传感器显示 `ns`，没有测量值。
完成码描述请求的传感器或数据，物理在位及 FRU 身份另需证据。其他失败完成码、带数据的
`CBh`、畸形读数以及仓库或传输失败都会使清单无输出。`sdr list`、裸 `sdr elist`、
`elist full` 和 `elist compact` 对非共享记录要求读取完成码成功。合成回放入口为
`python3 tools/sdr_inventory_missing_check.py`。

<a id="shared-compact-members"></a>

### Shared Compact members / 共享 Compact 记录的成员

`record.sensor_instances()` resolves shared Compact records with printable
ASCII names. It appends the declared decimal or alphabetic suffix directly
to the stored name, starting at the declared offset. For example, a base name
of `Bay ` with alphabetic offset 25 yields `Bay Z`, then `Bay AA`. The sensor
number increments for each member. The entity instance increments only when
the record declares it. Counts zero and one retain the base name and number.
The SDK rejects groups that reach sensor number `FFh`, exceed entity instance
127, or use a reserved suffix type. Resolved members keep the source raw name
bytes and route. [IPMI E7 Table 43-2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=562)

The list commands, including `sdr elist all`, `sdr elist compact`,
`sdr type`, `sdr entity` and `sensor list`, use the members in order.
A shared member with a completion-only `CBh` or `CDh` reply, or with
scanning enabled and no returned state byte, has an unavailable row. Other
members retain the state from their own replies. Repository, protocol and
transport errors still fail the acquisition. The fixed ipmitool 1.8.19
handler reads only each record's base number in the same synthetic inventory.
[Pinned handler](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sdr.c)

`record.sensor_instances()` 展开可打印 ASCII 的共享 Compact 记录。按声明偏移将数字或字母
直接追加到名称，逐一递增传感器编号。实体实例只在声明递增时递增。计数为 0 或 1 时保留原名称
和编号。编号触及 `FFh`、实体实例超过 127 或使用保留后缀类型会报错。成员保留原始名称字节和路由。
清单按顺序单独读取成员。共享成员只返回 `CBh` 或 `CDh`，或启用扫描却未返回状态字节时，显示为
不可用，其余成员显示各自的回复状态。固定 ipmitool 1.8.19 在同一合成清单中仅读取共享记录的起始编号。

`sdr elist fru` selects only FRU locator records in repository order, including
aliases. Text includes the logical FRU ID; CSV ends with entity ID and instance.
The command reads SDR metadata only, never sensors or FRU images.

`sdr elist mcloc` selects Management Controller Locator records (type `0x12`)
in repository order. The text table includes the stored static or dynamic flag
and controller address. CSV contains the name, `00h`, `ok` and entity ID/instance.
The address and displayed status describe the locator. The command reads only
the SDR repository. A selection with no matching records exits successfully
with empty output. The synthetic comparison covers both formats and the empty
selection.

`sdr elist generic` lists Generic Device Locator records (type `0x10`),
including repeated names and aliases in repository order. Text shows the
stored access address, slave address and OEM byte. CSV contains the name,
`00h`, `ns` and entity ID/instance. The command reads SDR metadata only and
exits successfully with empty output when selection matches no records.

```sh
python3 tools/sdr_read_check.py --scenario mc-locator-list --scenario mc-locator-no-match
python3 tools/sdr_read_check.py --scenario generic-locator-list --scenario generic-locator-no-match
```

To also run the ipmitool 1.8.19 handler in memory, add
`--reference-profile` with the path to a [pinned reference profile](IPMITOOL_REFERENCE.md).

`sdr entity 10.1` filters the same inventory to one SDR entity instance before
reading a sensor. The decimal entity ID is 0–255; an omitted instance or 127
selects all its instances, and explicit instances are 0–126. Matching Full and
Compact sensors are read in repository order within the existing inventory limits.
Event-only records and locators remain metadata; FRU images are never read.
Both extended text and `-c` CSV retain locator aliases. An empty match is successful
with no rows. This identifies a slot, not which part owned a past SEL event.

This command saves the listing using the CLI's usual host, user and environment password.

```sh
_build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  -H "$BMC_HOST" -U "$BMC_USER" -E -c sdr elist all > inventory.csv
```

`sdr list event` and `sdr elist event` select type `0x03` Event-Only records.
Both read only repository metadata, in record order. The short table shows the
name, `Event-Only` and `ns`. Extended text and `-c` CSV also show the sensor
number and entity ID/instance. An absent ID string prints an empty name.

`sdr type Fan` lists matching Full, Compact and Event-Only records in repository order.
It reads each matching Full or Compact sensor once and uses metadata alone for Event-Only rows.
Text uses extended rows. Add `-c` for the same CSV formats as the corresponding `sdr elist` commands.
A recognized type with no matches produces empty output and exits successfully.
`sdr type`, `sdr type list` and `sdr type help` display the type names. Supply a full,
case-insensitive name, quoting names with spaces, for example `sdr type "Power Supply"`.
In ipmitool 1.8.19 the catalog includes `FRU State`, but the name lookup ends at
`Version Change`. Unknown names and numeric strings such as `0x04` print a diagnostic and the catalog.

`sensor list` uses CSV and reads threshold settings for local Full threshold
sensors with fixed conversion through `04/27`. The columns use LNR/bit 2,
LCR/bit 1, LNC/bit 0, UNC/bit 3, UCR/bit 4 and UNR/bit 5 in that output order,
using the record's fixed conversion. Ordinary values keep three decimals;
large or small fixed values keep their exponent when needed. A clear mask bit,
undefined conversion, failed completion or empty response gives
`na`. Malformed nonempty responses fail with no partial list. Only read
requests are sent. `sdr list` never issues threshold queries.

For each standard dynamic `0x70` sample, the list uses the factors for that
sensor number and available raw byte. A measured zero is numeric. An unavailable
or scanning-disabled sample requires no factors lookup. The row stays in
repository order with `na` for its value and status when no sample is available,
Get Sensor Reading replies with completion-only `CBh`, or the factors command
returns a completion-only failure. Other reading failures, malformed replies and
transport failures still stop the list before it prints rows.

Dynamic threshold columns are `na`. ipmitool 1.8.19 fetches thresholds and can
apply the current reading's coefficients to a different raw threshold. Use
`sdr dynamic-thresholds <name>` to request factors for the individual advertised
threshold bytes. The synthetic comparison checks request order and display.
Actual calibration requires evidence from the device.

SDK callers can use `Client::read_dynamic_sensor_value_result(record)` to
retain `ReadingNotPresent` and `FactorsUnavailable(code)` during a batch.
Successful samples carry the reading flags and any factors used. The strict
`Client::read_dynamic_sensor_value(record)` raises for those two completion
failures.

For a non-analog threshold Full or Compact record, `sensor list` prints the
raw reading byte in hex and the reported comparison severity (`ok`, `nc`,
`cr` or `nr`), with an empty units column. An omitted comparison byte produces
`ns`. Unavailable or scanning-disabled readings show `na` for both value and
status. Compact rows use `na` for the six threshold settings and require only
Get Sensor Reading. [IPMI E7 §35.14](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=497)

非模拟阈值型 Full 或 Compact 记录在 `sensor list` 中以十六进制显示原始读数字节，
按比较状态显示 `ok`、`nc`、`cr` 或 `nr`，单位列为空。比较字节缺失时状态为 `ns`。
读数不可用或停扫时，读数和状态均为 `na`。Compact 的六个阈值设置列均为 `na`，只读取传感器。

For non-threshold Compact sensors in `sensor list` CSV, `discrete` describes
the sensor even when its reading is unavailable or scanning is disabled.
The value and status columns both show `na`. The in-memory
`compact-list-unavailable` fixture compares readable, unavailable and disabled
rows with ipmitool 1.8.19 and verifies one reading per row and no threshold queries.

`sensor reading` traverses once and reads only named sensors. Each repeated
argument samples the same first matching sensor again, in argument order.
Full and Compact sensors may coexist with Event-Only, standard locators and
opaque records. An Event-Only or locator record in the first matching position
produces no row and no device read, even if a later sensor has the same name.
The first matched sensor alone is checked for a supported route and conversion;
an unsupported selected sensor is reported and later requested names continue.
Unknown record types do not prevent a known-name match. Malformed identifiers
in known records still fail before any sensor reads. Run
`python3 tools/sdr_read_check.py` without a BMC to reproduce these cases.
For the compared linear cases, default text and `-c` CSV match the reference. A missing name reports an
error, continues with later names and produces a failing final exit. Compact,
unavailable and scanning-disabled readings produce no row; a readable Full
discrete sensor produces the reference diagnostic without changing a successful
exit. In the fixed-conversion path, completion failures and short Full readings
are skipped like the reference. Transport errors remain fail-closed and extra reading bytes are a strict local
boundary. Empty repositories return no rows and are never rebuilt, deliberately
avoiding ipmitool 1.8.19's rebuild attempt. In synthetic checks, named analog
reads also support the fixed formulas with the same Get Sensor Reading request.
Undefined or unrepresentable values produce a diagnostic and failing exit,
not zero, NaN or infinity. The `sdr list`, `sdr elist`, `sdr type/entity`
and `sensor list` views use the same fixed conversion. Undefined readings
do not report a healthy status. `sdr get` uses the same fixed conversion
for readings and static SDR fields without adding a live threshold query.

An explicitly named local Full analog threshold sensor with standard `0x70`
conversion uses two reads. Get Sensor Reading supplies the actual byte and
Get Sensor Reading Factors supplies the coefficients for that sensor number
and byte. Repeating a name samples it again and uses factors for the new byte.
The numeric output preserves small nonzero values such as `0.0003`.
Unavailable and scanning-disabled readings produce no row or factors request.
A failed or malformed dynamic reply stops the command with a diagnostic naming
the sensor. [IPMI E7 §§35.5, 36.2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=512)

对明确按名选中的本地 Full 模拟阈值传感器，标准 `0x70` 换算先取原始读数，再按同一传感器号和
原始字节读取系数。重复名称会重新采样、重新取系数。读数不可用或停扫时跳过该项；动态读取或系数
回复失败、格式不正确时，命令报出传感器名称并退出。

`cmd/moonipmi` 支持 `sdr info`、`sdr list [all|full|compact|event]`、`sdr elist [all|full|compact|event|fru|mcloc|generic]`、`sdr type [name]`、`sdr entity <id>[.<instance>]`、`sdr get <name>`、`sensor list` 与
`sensor reading <id>...`。`sdr info` 单次读取并输出全部参考字段，包括空间特殊值、操作位和
依赖能力的时间戳。清单命令在 10 秒内验证完整仓库（最多 64 条记录）并读取所选传感器，再输出结果。
仓库、路由或换算失败时不输出半份清单。读取 Full/Compact 传感器要求 owner=`0x20`、channel=0、
LUN=0、本地非共享记录、可打印 ASCII 名称和已知单位。SDR 清单使用固定换算。
`sensor list` 另支持标准 `0x70` Full 模拟阈值传感器。

`sdr list` 在验证仓库遍历后，按仓库顺序选择 Full 和 Compact 传感器，默认输出 CSV，
跳过其他记录。显式 `sdr list all` 保留原有 CSV 行为，适用于只含 Full 或 Compact
的仓库。需要 Event-Only 和设备定位元数据时使用 `sdr elist all`。

`sdr list full` 选择类型 `0x01`，`sdr list compact` 选择类型 `0x02`。两者均按仓库顺序
仅读取对应传感器，默认输出文本简表，`-c` 输出 CSV。无匹配记录时无输出。Compact 读数不可用时，
文本显示 `Not Readable`，离散传感器 CSV 显示 `No Reading`。没有任何已知标签的非零事件掩码保留数值。

`sdr elist` 按仓库顺序列出 Full 和 Compact 传感器，跳过其他记录类型。可用 `full` 或 `compact` 选择一种。
扩展表显示十六进制编号、区分上下限的阈值状态和实体。模拟读数末列显示读数与单位，最多 15 个字符。
离散读数末列列出已触发事件，没有事件时留空。

`sdr elist all` 按仓库顺序导出 Full、Compact、Event-Only 和标准设备定位记录，只有
Full 和 Compact 传感器需要读数。文本列出通用设备地址、逻辑或物理 FRU、静态或动态管理控制器。
加 `-c` 时，每条定位记录输出名称、`00h`、状态和实体 ID/实例。管理控制器的状态为 `ok`，
通用设备和 FRU 为 `ns`。这些字段均来自 SDR，无需访问被定位的设备。实体关联记录没有输出行，
空仓库输出为空且退出成功。

`sdr elist fru` 仅读取 SDR 元数据，按仓库顺序列出 FRU 定位记录及别名，不读取传感器或 FRU 镜像。
文本包含逻辑 FRU ID，CSV 末列为实体 ID 和实例。

`sdr elist mcloc` 只读 SDR 仓库，按顺序列出管理控制器定位记录（类型 `0x12`）。
文本包含记录中的静态或动态标志及控制器地址，CSV 输出名称、`00h`、`ok` 和实体 ID/实例。
地址和状态来自定位记录。没有匹配项时输出为空并成功退出。上方合成用例覆盖文本、CSV 和无匹配场景。

`sdr elist generic` 只读 SDR 元数据，按仓库顺序列出通用设备定位记录（类型 `0x10`），
保留同名条目和别名。文本显示记录中的访问地址、从设备地址和 OEM 字节，CSV 输出名称、
`00h`、`ns` 和实体 ID/实例。没有匹配项时输出为空并成功退出。

`sdr entity 10.1` 先按 SDR 槽位过滤，再按仓库顺序读取命中的 Full/Compact 传感器。
实体 ID 为十进制 0–255，实例取 0–126；省略或填 127 时匹配该实体全部实例。
Event-Only 和定位条目仅显示元数据，不读取 FRU 镜像；文本和 CSV 保留定位别名。
没有匹配项时不输出并成功退出。该命令只定位槽位，不推断历史 SEL 事件归属。

`sdr list event` 和 `sdr elist event` 选择类型 `0x03`，按仓库顺序仅读取 Event-Only 记录元数据。
短表显示名称、`Event-Only` 和 `ns`。扩展文本和 `-c` CSV 还显示传感器编号、实体 ID 和实例。
记录没有名称时，名称列留空。

`sdr type Fan` 按仓库顺序列出同类型的 Full、Compact 和 Event-Only 记录。每个匹配的
Full 或 Compact 传感器读一次，Event-Only 行只取元数据。默认输出扩展表，`-c` 使用相应
`sdr elist` 命令的 CSV 行格式。已知类型没有匹配记录时，输出为空且退出成功。
`sdr type`、`sdr type list` 和 `sdr type help` 可查看类型名。名称须完整，忽略大小写，
带空格时加引号，如 `sdr type "Power Supply"`。固定参考的目录列出 `FRU State`，
名称查找止于 `Version Change`。无法识别的名称和 `0x04` 等数字字符串会输出诊断和类型目录。

`sensor list` 输出 CSV，通过 `04/27` 读取使用固定换算的本地 Full 阈值传感器的设置值。
六列依次为 LNR/位 2、LCR/位 1、LNC/位 0、UNC/位 3、UCR/位 4、UNR/位 5，
按 SDR 固定换算，普通值保留三位小数，必要时保留科学记数的指数。
掩码未声明、换算无定义、完成码失败或空响应输出 `na`。非空畸形响应报错且不输出部分清单。
`sdr list` 不发送阈值查询。

标准动态 `0x70` 样本按同一传感器号与有效原始字节取得系数，有效零值正常显示。
读数不可用或停扫时不查系数。读数命令仅返回 `CBh`，或系数命令仅返回失败完成码时，
仍按仓库顺序保留该行，读数和状态为 `na`。其他读数失败、畸形响应或传输失败仍使清单无输出。
动态阈值列显示 `na`，取得各阈值字节的换算可用 `sdr dynamic-thresholds <name>`。
SDK 可通过 `Client::read_dynamic_sensor_value_result(record)` 区分上述单项失败。

`sensor list` 的非阈值 Compact 行在读数不可用或停扫时仍保留 `discrete` 列，读数和状态均为 `na`。
`compact-list-unavailable` 用例一次对照可读、不可用与停扫三种行，每行读取一次且不查询阈值。

`sensor reading` 一次遍历且仅读取命名传感器。重复传入同一名称时，按参数顺序对首个匹配的传感器重新采样。
Full/Compact 传感器可与 Event-Only、标准定位和未知记录并存。若首个同名项仅是元数据，
不访问设备，也不跳过它去读后面的同名传感器。只对实际匹配的传感器检查路由和换算；
所选项不支持时报告后继续处理其他名称。已知记录中的畸形标识仍在读取传感器前导致失败；合成复验运行 `python3 tools/sdr_read_check.py`。
已对照的线性用例中，默认文本和 `-c` CSV 均对齐参考。名称缺失会报错、继续处理后续名称并以失败退出；Compact、不可用和
停扫读数不输出记录，可读 Full 离散传感器输出参考诊断但不改变成功退出。完成码失败和 Full 短读按参考
跳过；传输错误仍中止，多余读数字节为严格本地边界。空仓库不输出记录且绝不重建，有意不执行
ipmitool 1.8.19 的重建路径。按名读取的固定函数使用同一个只读请求；
无法表示的值报错退出，不显示为零、NaN 或无穷。`sdr list/elist/type/entity` 和 `sensor list`
也使用同一固定换算，读数无定义时不显示正常状态。详细 `sdr get` 的读数、静态范围和可读阈值也采用固定换算，不增加实时阈值请求；非线性公式不套用线性容差。

Reproduce the entity-selection checks on synthetic records, without a BMC: 用合成记录复验实体筛选，无需连接 BMC：

```sh
moon test cmd/moonipmi --target native --deny-warn --frozen --filter 'SDR entity*'
```

## Actual ipmitool comparison / 实际 ipmitool 对照

Install the README dependencies and **ipmitool 1.8.19**, then run:
准备 README 依赖及 **ipmitool 1.8.19** 后运行：

```sh
moon build --target native --deny-warn
python3 tools/sdr_check.py \
  --moon-client _build/native/debug/build/examples/sdr/sdr.exe \
  --output _build/sdr-comparison.json
python3 tools/sdr_cli_check.py \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/sdr-cli-comparison.json
```

Use the focused Full Sensor check to compare mixed-repository text and CSV,
a Compact-only repository, and the existing CSV listing.

定向 Full Sensor 检查覆盖混合仓库的文本与 CSV、仅含 Compact 的仓库及既有 CSV 清单。

```sh
python3 tools/sdr_cli_check.py --sdr-full \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/sdr-full-comparison.json
```

Use `--sdr-compact` in place of `--sdr-full` for the mixed-repository Compact
text/CSV and Full-only no-match comparisons. The checker verifies the order of
sensor reads and that neither client requests thresholds. `--sdr-elist-compact`
compares the extended table, CSV, a no-match repository and all six threshold severities.
`--sdr-elist` compares the default and Full-only extended listings, including a
repository with only an Entity Association record.
`--sdr-event` compares both Event-Only commands in text and CSV on mixed and
no-match repositories. It checks header traversal order and zero sensor or threshold queries.
`--unit-labels` compares all six rate codes, percentage and unit modifiers across
the short and extended Full tables, their CSV output and `sensor list` CSV.
The CLI displays the base unit and its modifier (e.g. `Joules` or `Watts/Volts`).
The SDK also includes the encoded rate in `sensor.unit()` (e.g. `Joules/s`).
`--dynamic-sensor-list` compares the ordered fixed and dynamic CSV rows,
including zero, unavailable samples and missing factors. It also verifies the
request differences and the strict response boundaries.

将 `--sdr-full` 换为 `--sdr-compact`，可对照混合仓库的 Compact 文本和 CSV，以及仅含 Full
记录时的空输出。检查器验证传感器读取顺序和阈值请求数为零。
`--sdr-elist-compact` 另对照扩展表、CSV、无匹配记录及六种阈值状态。
`--sdr-elist` 对照默认及仅 Full 的扩展清单，包含仅有实体关联记录的仓库。
`--sdr-event` 对照两个 Event-Only 命令在混合及无匹配仓库上的文本和 CSV，验证头部遍历顺序，
并检查传感器读数与阈值请求均为零。
`--unit-labels` 对照 Full 短表、扩展表、两者的 CSV 和 `sensor list` CSV，覆盖六种速率、
百分比和复合单位。CLI 显示基本单位及其修饰（如 `Joules`、`Watts/Volts`），
SDK 的 `sensor.unit()` 还显示记录标明的速率（如 `Joules/s`）。

The runner opens a fresh loopback BMC/session for each client/command. All receive
identical synthetic SDR and reading bytes; the fixture does not identify clients.
It actually executes **`ipmitool -c sdr list all`** and **`ipmitool -c sensor list`**,
not raw-command output interpreted as an SDR test. The example is loopback-only
and uses public synthetic credentials; no real BMC is contacted.

每个客户端/命令使用新的本机 BMC/会话，收到完全相同的合成 SDR 和读数字节，模拟器不识别客户端。
实际执行上述两个 ipmitool 命令，不把 raw 读数包装成 SDR 对照。示例仅支持 loopback，
使用公开合成凭据，不接触真实 BMC。

The direct CLI checker separately compares complete stdout/stderr/exit behavior
and request sequences for `sdr info`, `sdr list all`, `sensor list` and
`sensor reading`, including every threshold readable bit, conversion,
non-integer values, multiple names and recoverable failures. It records **85
executions / 52 leaves per platform**: 33 complete reference matches, two empty
cases without the reference rebuild, nine failures without partial output and
eight safe local boundaries. Empty and local boundary cases are not claimed as
reference output matches. The earlier CI workflow included the direct CLI
checker on Linux and macOS. Only the Linux job included the SDK comparison. The
[current offline workflow](QUICKSTART.md#offline-review) skips both comparisons.

直接 CLI 检查器另行对照 `sdr info`、`sdr list all`、`sensor list` 与 `sensor reading`
的完整 stdout/stderr/退出行为和请求序列，覆盖每个阈值 readable 位、换算、非整数值、多名称及
可恢复失败。每平台记录 **85 次执行、52 个叶项**：33 项完整参考对照、两项不执行参考重建的空仓库、
九项故障无部分输出及八项本地安全边界。空仓库和本地边界不宣称与参考输出一致。
旧版 CI 在 Linux 和 macOS 都配置了直接 CLI 检查器，原 SDK 对照只在 Linux 任务中配置。
[当前离线流程](QUICKSTART.md#offline-review)不运行这两组对照。

| Synthetic sensor / 合成传感器 | Compared result / 对照结果 |
|---|---|
| Temperature / 温度 | 42 degrees C, `ok` |
| Voltage / 电压 | 12 Volts, negative decimal exponent / 负十进制指数 |
| Fan / 风扇 | 6000 RPM, multiplier 60 / 倍率 60 |
| Power / 功率 | 150 Watts, signed B offset / 带符号 B 偏移 |
| Signed + one's complement / 补码与反码 | -10 degrees C each / 均为 -10 |
| Unavailable + scanning disabled / 不可用与停扫 | No numeric value / 无数值 |
| Events disabled / 事件关闭 | 42 degrees C remains usable / 仍可读 |
| Upper critical / 上限严重 | 80 degrees C, `cr` |
| Compact intrusion / Compact 入侵 | Asserted bit 0 and matching `sdr` event text / 位 0 与事件文字一致 |

This gives **33 output comparisons** (11 records × three output modes), plus nine
MoonBit repository scenarios: empty, count limit, no reservation support, expired
reservation, cycle, early end, changed next ID, short chunk and wrong record ID.
The runner checks actual authenticated SDR/reading commands, full traversal and
successful close, not only exit codes. On repository failures the example aborts
locally; no partial sensor inventory is emitted.

共 **33 项输出对照**（11 条记录 × 三种输出），另有九项 MoonBit 仓库场景：空仓库、计数超限、
无预留能力、预留失效、循环、提前结束、next ID 改变、短片段、记录 ID 错误。
运行器检查实际认证命令、完整遍历和成功关闭，不只检查退出码。仓库错误时示例在本地中止，
不输出部分传感器清单。

Formatting and unavailable-unit display differ: `sdr` hides units when unavailable;
`sensor list` uses `na`, sometimes with a blank unit. Compare units for usable
analog values, normalise missing readings, and separately verify MoonBit's distinct
unavailable/scanning-disabled states. Compact `sensor list` prints status bytes
high-text-first (`0x0100` for bytes `01 00`); this is not the library's little-endian
mask value `1`. The runner asserts both actual representations.

格式和无效单位显示存在差异：`sdr` 隐去不可用单位，`sensor list` 显示 `na` 且有时留空单位。
只对有效模拟值比较单位，归一化缺失读数，并单独断言 MoonBit 的不可用/停扫区别。
Compact 的 `sensor list` 将 `01 00` 显示为 `0x0100`，不同于库中小端掩码整数 `1`；
运行器断言这两种真实表示。

Calibration accuracy/tolerance, non-ASCII ID decoding, Device SDRs, bridged
sensors, shared-record expansion, dynamic/OEM factors, full vendor event
tables, the broader `sensor get` forms, threshold writes and unfiltered non-CSV list output remain outside
this comparison. The original fixture reports no readable dynamic thresholds; the
direct CLI checker separately supplies each readable bit and real setting values.
Threshold **writes** are not implemented. Go-ipmi is not part of this comparison.

本阶段不含精度/容差、非 ASCII 名称解码、Device SDR、桥接、共享记录展开、动态/OEM 因子、
完整厂商事件表、更广的 `sensor get`、阈值写入及未筛选清单的非 CSV 输出。原 fixture 默认报告无可读动态阈值，
直接 CLI 检查器另行覆盖每个 readable 位及真实设置值；阈值**写入**仍未实现。
此对照不包括 go-ipmi。

## SDR listing acceptance / SDR 清单验收

| Status / 状态 | Local repository behavior / 本地仓库行为 |
|---|---|
| Reference matches / 已对照 | Short Full and Compact tables, extended mixed and type-filtered tables, and Event-Only metadata match the pinned reference on the fixtures above. The checks compare stdout, stderr, exit code, record-header order and selected sensor queries. / 上述样例对照 Full、Compact 短表，混合及分类扩展表，以及 Event-Only 元数据，同时检查输出、错误、退出码、记录头顺序与所选传感器的请求。 |
| Processor events / 已对照 | Compact Processor sensors (type `07h`, event type `6Fh`) name standard offsets 0–12 in ascending bit order. Mask `0x3` prints `IERR, Thermal Trip`. The SDK exposes the same labels per offset. / Compact Processor 专用事件按位序显示标准偏移 0–12。掩码 `0x3` 显示 `IERR, Thermal Trip`，SDK 可按偏移读取名称。 |
| Entity Presence / 实体在位状态 | For Compact type `25h` with event type `6Fh`, offsets 0, 1 and 2 display `Present`, `Absent` and `Disabled` in extended text and CSV. The short text table shows the raw reading. / Compact 实体在位传感器的扩展文本和 CSV 按偏移 0、1、2 分别显示这三个状态，短表文本显示原始读数。 |
| Drive Slot / 磁盘槽位 | For Compact type `0Dh` with event type `6Fh`, extended text and CSV name all nine standard states (offsets 0–8) in bit order. Mask `0x7` prints `Drive Present, Drive Fault, Predictive Failure` and bit 8 prints `Rebuild Aborted`. Short text shows the raw reading. If any bit 9–14 is set, moonipmi shows the entire mask in hex. ipmitool omits those bits. / 扩展文本和 CSV 按位序显示全部九个标准状态。短表显示原始读数。偏移 9–14 中有任一位置位时，moonipmi 显示完整十六进制掩码，ipmitool 省略这些位。 |
| Non-analog Full states / 非模拟 Full 状态 | Full SDRs explicitly declaring a non-analog format reuse the Processor, Drive Slot and Entity Presence labels in extended text and CSV. When an unassigned bit is set, MoonIPMI shows the whole numeric mask. / 明确声明为非模拟量的 Full SDR 在扩展文本和 CSV 中复用处理器、磁盘槽位和实体在位状态名称。置位中含未定义位时，MoonIPMI 显示完整掩码。 |
| Unassigned Processor offsets / 保留差异 | When offset 13 or 14 is asserted, the CLI displays the entire numeric mask, including any known states. The reference omits unassigned offsets. / 偏移 13 或 14 置位时，CLI 显示包含所有已置位状态的完整掩码。参考省略未定义偏移。 |
| Default presentation / 兼容性取舍 | Bare `sdr list` defaults to CSV here and to text in the reference. On a mixed repository, `-c sdr list` selects Full and Compact sensors in both CLIs. The read-only demo already passes `-c` explicitly. / 裸 `sdr list` 在本项目默认输出 CSV，参考默认输出文本。混合仓库中，两套 CLI 均可用 `-c sdr list` 输出 Full 和 Compact 传感器。仓库内的只读演示已显式传入 `-c`。 |
| Missing threshold status / 兼容性取舍 | With reading `2a c0`, short `sdr list full` prints the value and `ns`. The reference prints `ok`. The comparison byte is absent, so the SDK retains `MissingStatus`. An explicit clear mask yields `ok`, upper critical yields `cr`, and unavailable or disabled readings yield `ns` in both short tables. / `2a c0` 含读数但缺阈值比较字节，Full 短表报告数值与 `ns`，参考报告 `ok`，SDK 保留 `MissingStatus`。明确返回零掩码、上限严重、不可用和停扫时，两者分别显示 `ok`、`cr`、`ns`、`ns`。 |
| Local boundaries / 本地边界 | Empty repositories stay empty. Traversal errors yield no partial inventory. The checks above distinguish these outcomes from reference output matches. / 空仓库保持为空，遍历失败不返回部分清单。上述检查单列这些结果。 |
| Outside this subset / 本轮范围外 | Hardware behavior, bridged or shared sensors, Device SDRs, OEM-specific inventories, `sdr entity` and `sdr get` are outside this local listing comparison. / 实机行为、桥接与共享传感器、Device SDR、OEM 专用清单及 `sdr entity`、`sdr get` 超出本地清单对照范围。 |

Run the checker above with `--listing-states` for the Processor, threshold-status and CSV-default cases.
It asserts each client's exact output for documented differences and records those cases separately.
The `--sdr-full` regression also checks the legacy `sdr list all` invocation without `-c`.
For the missing-byte case, the extended table in both clients displays `ok`. Applications needing
the threshold comparison state can inspect `sensor.state(reading)`.
The threshold byte and Processor event are defined in Tables 35-15 and 42-3 of the [IPMI specification](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf).

将上述检查器选项换为 `--listing-states` 可复现 Processor 事件、Full 阈值状态及默认 CSV 三组场景。
对已知差异，检查器分别断言两个 CLI 的完整输出，并在报告中单列。
`--sdr-full` 回归还覆盖了旧脚本省略 `-c` 调用 `sdr list all` 的形式。
缺少比较字节时，两个客户端的扩展表都显示 `ok`。需要判断阈值比较状态的应用可读取 `sensor.state(reading)`。

## References / 参考

- [IPMI 2.0 specification](https://www.intel.de/content/dam/www/public/us/en/documents/product-specifications/ipmi-v2-rev1-1-spec-errata-6-markup.pdf):
  SDR repository commands, Full/Compact records and sensor unit codes.
- [ipmitool 1.8.19 sensor logic and conversion](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sdr.c)
- [ipmitool 1.8.19 record layouts](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/include/ipmitool/ipmi_sdr.h)

These are specification/behaviour references, not copied runtime source or new
dependencies. Tests establish synthetic interoperability, not real hardware
compatibility, production readiness or a security audit.

以上为规范和行为参考，不复制运行时代码、不新增依赖。验证证明合成互操作，
不证明真实硬件兼容、生产可用或通过安全审计。
