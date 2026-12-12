# Read-only chassis, FRU and SEL / 只读机箱、FRU 与 SEL

This checkout extends the existing suite-17/User client. These APIs are unreleased;
Mooncakes 0.1.0 is unchanged. There are no new runtime dependencies or control commands.
All examples below assume an already authenticated client for an explicitly authorised peer.

当前源码扩展既有 suite 17/User 客户端；这些 API 尚未发布，Mooncakes 0.1.0 不变。
不增加运行时依赖或控制命令。以下代码假定已连接明确授权的对端。

See the [read-only verification map](READ_ONLY_VERIFICATION.md) for offline
checks and their evidence limits. 离线复现命令与证据边界见[只读功能复现索引](READ_ONLY_VERIFICATION.md)。

## Chassis diagnostics / 机箱诊断

```moonbit
let capabilities = client.chassis_capabilities()
let status = client.read(GetChassisStatus).chassis_status()
let restart = client.restart_cause()
```

Capabilities retain the flags and FRU/SDR/SEL/system-management addresses plus the
optional bridge address. Addresses are metadata, never destinations to follow.
Restart cause/channel are numeric; `restart.description()` names known causes and
returns `None` for reserved values. Known descriptions match ipmitool 1.8.19. Each request has the client's exchange deadline.
None of the reads described here issues a power, reset, boot, identify or front-panel control.

能力结果保留标志、FRU/SDR/SEL/系统管理地址及可选桥接地址；地址仅作元数据，不自动访问。
重启原因和通道保留数值，`restart.description()` 返回与 ipmitool 1.8.19 一致的已知描述，保留值返回 `None`。
每次请求沿用客户端交换超时。本节的读取不会发送电源、复位、启动、定位或前面板控制。

`chassis capabilities` shows the result of one `00/00` Get Chassis Capabilities
command (§28.1). It treats flags as declarations, not current conditions. Raw
addresses stay visible; zero is unspecified, malformed encodings are not
guessed, and an omitted optional bridge address is not presented as a returned
value. The command does not contact or route to any listed address. In-memory
verification: `python3 tools/chassis_capabilities_check.py`.

`chassis capabilities` 仅显示能力声明和地址元数据，不代表当前状态。保留原始地址，区分
零、异常编码和省略的桥接字段，不向所报告的地址发送请求。

Stored self-test results and the power-on counter are now available alongside
these chassis reads; see [management status](MANAGEMENT.md) for API examples,
reference self-test exit differences and the POH rounding difference.

现也可读取已有自检结果与累计通电计数；[管理状态](MANAGEMENT.md)说明 API、参考自检退出差异和计数显示舍入差异。

## Basic FRU inventory / 基础 FRU 清单

```moonbit
let inventory = client.fru_inventory(0, max_bytes=8192, timeout_ms=10000)
// inventory.chassis / .board / .product are optional FruArea values.
// area.fields keeps standard field order followed by custom fields.
```

The device ID is explicit; no automatic FRU locator discovery or bridging. Defaults
are 8192 bytes and a 10-second overall deadline; accepted limits are 8..65535 bytes
and 1..60000 ms. The deadline covers info, all reads and decoding, in addition to
per-exchange deadlines. Requests start at up to 16 bytes. Inventory size is
always bytes. On word-access devices the offset and returned count are words,
while the requested count remains bytes, matching ipmitool 1.8.19. Short positive
responses advance by the actual returned count; zero, overlong or inconsistent
responses fail. On a Read FRU Data `CAh` completion for a count greater than eight,
the client lowers the limit to eight bytes for this attempt and reads the same
offset. Accepted chunks remain in the current inventory buffer. The deadline,
count checks and whole-image validation still apply. Failure aborts the local
session without returning a partial inventory.

`python3 tools/fru_chunk_check.py --reference-profile <profile.json>` reproduces
the capped byte- and word-access reads against ipmitool 1.8.19. The fixed reference
decreases the requested size in steps. MoonIPMI uses one reduction to eight bytes
for `CAh`. The test also covers a limit reported after successful progress and
rejection at the smaller size. [IPMI §34.2 and Table 5-2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=477)

Standard local FRU IDs are 0–254. The SDK rejects `FFh` before Area Info or
inventory requests, and the CLI does not follow any locator with that reserved
ID (IPMI §34.1–§34.2). This does not prevent inspection of raw saved locator data.

Common-header and area versions, offsets, overlap, length, checksums, required
fields, terminators and padding are validated. Field ordering:

- Chassis: part number, serial number, custom fields.
- Board: manufacturer, product, serial number, part number, FRU file ID, custom fields.
- Product: manufacturer, name, part/model number, version, serial number, asset tag,
  FRU file ID, custom fields.

`FruField.raw` and `.encoding` always remain available. `.text` decodes type-1 BCD Plus high nibble first using
`0123456789 -.:,_` and expands type-2
packed 6-bit ASCII independently of the area language. As in ipmitool 1.8.19,
a short final group is zero-filled to four characters. Type-3 text uses
printable ASCII/Latin-1 for English codes 0 and 25 and little-endian UTF-16
for other defined languages (FRU §§10–15). Chassis fields, Board Serial and
Board FRU File ID, and Product Serial always use the English interpretation.
The CLI emits decoded strings as UTF-8. Unknown language codes, malformed text,
controls and direction overrides remain raw rather than becoming a fabricated
name or identity. Board manufacturing time is
raw minutes since 1996-01-01, zero meaning unspecified. Internal-use and
MultiRecord areas are preserved raw; MultiRecord framing and both checksums
are validated. `FruInventory::power_supplies()` separately decodes selected
ratings from revision-2 Power Supply Information records (type `0x00`) using
[FRU Information Storage Definition rev. 1.3, Table 18-1](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-platform-mgt-fru-info-storage-def-v1-0-rev-1-3-spec-update.pdf).
`FruInventory::power_rails()` decodes nominal voltage, current, ripple and
output identity from DC Output/DC Load records, including the extended variants
defined in sections 18.2–18.3. Other record types stay opaque. No FRU editing
or writing. A mutable FRU is not an atomic snapshot;
checksums detect some inconsistent reads, not all concurrent changes.

FRU 类型 3 文本按规范区分英语 0/25 的 ASCII/Latin‑1 与其他已定义语言的 UTF‑16LE；机箱、板卡
序列号/FRU 文件 ID 和产品序列号始终按英语编码。CLI 以 UTF‑8 显示合法文本；未知语言、错误码元、
控制符和方向覆盖保留原始字节，不为历史快照补造名称或资产身份。

`fru decode <file> input` displays the stored Power Supply Information input
ratings (Table 18-1). It shows signed voltage endpoints as recorded, an optional
second range, declared DC-only or frequency endpoints, the optional inrush
rating, and dropout tolerance. The SDK entry is
`FruInventory::power_input_specs()`. These are stored specifications, not
measured values, safety limits for actual equipment, or power controls.

`fru decode <file> input` 离线显示电源输入规格，保留带符号的原始电压端点、可选第二范围、
频率或声明的直流输入、浪涌及掉电容限。仅为镜像里的标称信息，不代表实际测量、电气安全建议或控制。

`fru decode <file> power-signals` reports the Power Supply Information
declarations in FRU §18.1.12 and §18.1.15. It distinguishes an unadvertised
predictive failure pin, a declared digital failure polarity, and an advertised
tachometer's pulses per rotation and lower threshold in rotations per second.
Autoswitch and power factor correction are advertised flags. The two raw
bytes stay visible even where the threshold is inapplicable. The command
neither reads current signals nor establishes equipment compatibility.
SDK: `FruInventory::power_signals()`.

`fru decode <file> power-signals` 区分未声明预测故障信号、数字引脚故障极性及转速计参数，
同时报告自动切换和功率因数校正的声明。原字节仍可查看；不读取实时信号或判断电气兼容。

`fru decode <file> rail-voltage` shows the three signed stored voltage
fields for DC Output, DC Load, and their extended variants (§18.2–18.3).
It distinguishes the named Output extrema from the Load minimum/maximum
fields. Each uses the stored signed 10 mV unit, independent of current
scaling. The wording for Output differs between the table and prose;
this view does not add or subtract those fields from nominal, reorder
them, or treat them as operating or measured limits. SDK:
`FruInventory::rail_voltage_specs()`. Existing `rails` output is unchanged.

`fru decode <file> rail-voltage` 只显示普通和扩展 DC 输出/负载记录中的三个带符号电压字段，
单位均为 10 mV 步长；不据措辞差异将其与标称值相加减，也不推断实际范围。原有 `rails` 输出不变。

`fru decode <file> file-ids` shows the stored Board and Product FRU File IDs
using the same field labels as verbose `fru print` in ipmitool 1.8.19. It
validates the entire saved image first. An absent area or empty field emits
no row. If both IDs are unavailable because the fields are empty or absent,
the command exits successfully with empty stdout. A decoding error reports
failure before any rows appear. These are distinct stored fields alongside the
inventory's serial numbers and asset tags. Reproduce the comparison with
`python3 tools/fru_file_check.py <native-cli> --reference-profile <profile.json>`.

`fru decode <file> file-ids` 离线显示 Board 和 Product 的 FRU 文件 ID，先校验整份镜像。
区域缺失或字段为空时省略对应行。两项均为空或缺失时成功退出且输出为空。若解码失败，则在
输出任何行之前报错。FRU 文件 ID 与序列号及资产标签是各自独立的库存字段。

`FruInventory::product_identity()` returns nonempty Product Area serial
number and asset-tag text without substituting a Board or Chassis serial.
`fru compare-identity <before-file> <after-file>` validates both local FRU
images before printing their fields and whether each changed. If either
field is unavailable, that field is not comparable. The SDK exposes the
same typed comparison through `FruProductIdentity::compare(other)`.
Comparisons use exact decoded text without case folding, trimming, Unicode
normalization or substituting an unavailable side. Neither interface infers
device location, physical presence, or a part replacement from these fields.

`fru compare-identity` 校验两份本地镜像后逐项对照产品序列号和资产标签，不用主板或机箱
序列号替代；任一侧不可读时该字段不可比较。它不据此推断槽位、实体在位或实物更换。
SDK `FruProductIdentity::compare(other)` 返回同样的类型化结论，比较原样解码文本，
不折叠大小写、空白或 Unicode，不补造任一侧。

设备 ID 必须明确指定，不自动发现或桥接。默认最多 8192 字节、整体 10 秒；允许范围为
8..65535 字节与 1..60000 毫秒。整体时限覆盖信息、全部分块和解析，逐次超时仍生效。
每次最多请求 16 字节。清单大小始终以字节计；字访问设备的偏移和返回计数以字计，
请求计数仍以字节计，与 ipmitool 1.8.19 一致。有效短响应按实际长度推进；零长度、
超长或不一致响应报错。读取数据请求超过 8 字节且设备返回 `CAh` 时，本次读取将分块上限降为
8 字节，从原偏移继续，保留本次已接收的有效分块。整体时限和整份镜像校验继续适用。失败时关闭
本地会话，不返回部分清单。
BMC 可能保留远端会话直到其空闲超时。

本地 FRU ID 为 0–254；SDK 在访问前拒绝保留的 `FFh`，CLI 也不跟随这类定位记录，
不影响查看保存的原始数据。

校验头部/区域版本、偏移、重叠、长度、校验和、必需字段、结束标记和填充。
字段按规范顺序保留：机箱为部件号/序列号；主板为厂商/产品/序列号/部件号/FRU 文件 ID；
产品为厂商/名称/型号/版本/序列号/资产标签/FRU 文件 ID，其后为自定义字段。
保留字段编码和原始字节。type-1 BCD Plus 从高半字节开始，按 `0123456789 -.:,_` 解码。
它和 type-2 压缩 6 位 ASCII 的解码均独立于区域语言，最后不足三字节的一组
按 ipmitool 1.8.19 的方式补零并输出四个字符。机箱或语言码零区域的 type-3 可打印 ASCII 也可解码为文本。
不支持的编码或语言返回 `None`。制造时间保留从 1996-01-01 起的分钟数，零表示未指定。
内部区和多记录区保留原始数据并校验多记录结构及校验和；电源规格、DC 输出和负载可单独解码，其他类型仍保留原始内容。不提供 FRU 写入。
FRU 读取不是原子快照，校验和不能发现全部并发变化。

### Decode a FRU image offline / 离线解码 FRU 映像

A native consumer of the current SDK archive can use `decode_fru_inventory` to
read saved bytes. Import `pangbit/moonipmi` as `@ipmi` and run the example below.
The synthetic product area contains the packed asset tag `LAB1`.
[FRU type/length format, section 13](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-platform-mgt-fru-info-storage-def-v1-0-rev-1-3-spec-update.pdf#page=15).

当前 SDK 归档的原生消费者可通过 `decode_fru_inventory` 读取离线字节。以 `@ipmi` 导入
`pangbit/moonipmi` 后运行下面的示例。合成产品区包含压缩编码的资产标签 `LAB1`。

```moonbit
///|
fn main raise {
  let header = b"\x01\x00\x00\x00\x01\x00\x00\xfe"
  let area = b"\x01\x02\x00\xc0\xc0\xc0\xc0\xc0\x83\x6c\x28\x46\xc0\xc1\x00\x5f"
  let inventory = @ipmi.decode_fru_inventory(header + area)
  guard inventory.product_identity().asset_tag is Some(tag) else {
    fail("missing product asset tag")
  }
  println("Product asset tag: \{tag}")
}
```

### Interpret the saved Board manufacturing date

The Board Info Area stores a three-byte little-endian minute count from
1996-01-01 00:00. The field carries no time zone or era number.
`decode_fru_inventory(image).board` exposes the original count as
`manufacturing_minutes`, including `Some(0)` for an unspecified date.
For an archive, keep the original FRU image with the rendered date and
record the rendering time zone. The date comes from the board field. The archive's capture time and file modification time are separate.
[Intel FRU §11, Table 11-1](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-platform-mgt-fru-info-storage-def-v1-0-rev-1-3-spec-update.pdf#page=13)

| Complete synthetic image | Stored bytes, low first | SDK minutes | CLI date with `TZ=UTC` |
|---|---|---:|---|
| `unspecified.fru` | `00 00 00` | 0 | Unspecified |
| `early.fru` | `03 02 01` | 66,051 | 1996-02-15 20:51 UTC |
| `maximum.fru` | `ff ff ff` | 16,777,215 | 2027-11-24 20:15 UTC |

```sh
for image in examples/fru_board_date/*.fru; do
  LC_ALL=C TZ=UTC moonipmi fru decode "$image"
done
```

MoonIPMI follows ipmitool 1.8.19 for these images. The minute after the
maximum would require 16,777,216 and cannot be encoded directly. A stored
zero therefore supplies no evidence for 2027-11-24 20:16 UTC.
[ipmitool 1.8.19 date conversion](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/include/ipmitool/ipmi_fru.h#L597-L613)

OpenBMC entity-manager commit `d17454f` assumes its supported hardware was made in 2006 or later. It adds
2²⁴ minutes when the initial date falls before 2006-01-01. That
policy maps even zero to 2027-11-24 20:16 UTC. Applying it to an archive
would require independent evidence about the device and its date policy.
[OpenBMC implementation and rationale](https://github.com/openbmc/entity-manager/commit/d17454f91689b18ab45eddba76a413f4553f29ad)

### Extract the Internal Use Area from a saved FRU image

To compare just this area between two archived FRU images, extract it from each
image and compare the resulting bytes. Other inventory areas may change
independently. From the SDK root, inspect the bundled synthetic example:

```sh
moonipmi fru decode examples/fru_internal_use/with-multirecord.fru internal-use raw | od -An -tx1
```

This prints `01 ab 00 00 00 00 00 00`. The binary output includes the format
byte and trailing zeros, up to the next area or the end of the saved image.
The decoder validates the image before emitting bytes. If the common header
declares no Internal Use Area, the command exits 1 with empty stdout. Check
the extraction exit status before comparing files. The SDK exposes the same
optional bytes as `decode_fru_inventory(image).internal_use`.

The area’s contents are implementation-specific. The reference comparison
covers the bytes exported by ipmitool 1.8.19 on synthetic byte-access images.
[FRU Information Storage Definition §9](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-platform-mgt-fru-info-storage-def-v1-0-rev-1-3-spec-update.pdf#page=11) · [ipmitool Internal Use Area reader](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_fru.c#L4268)

### Recorded system GUID / 已记录的系统 GUID

`fru decode <file> system-guid` reads only explicit System Unique ID fields
in a saved image (FRU §18.4, type `0x03`, subrecord `0x07`). These are raw
16-byte SMBIOS GUID copies. All-zero and all-`FF` are distinct absent and
unset placeholders; byte order is not normalized. Duplicates remain in file
order. The view does not interpret URLs or addresses, query any system,
replace Product Area serial/asset tags or equate a system GUID with a
management controller GUID. SDK: `FruInventory::recorded_system_guids()`.

`fru decode <file> system-guid` 只查看明确记录的 SMBIOS GUID 原始 16 字节，不交换字节序。
区分全零未提供和全 FF 未设置，保留重复记录与顺序。不会解释或访问地址，也不替换产品序列号、资产标签，
或将系统 GUID 当成管理控制器的标识。

`fru decode <file> management-names` shows System Name and Component Name
subrecords only (FRU §18.4, `03/02` and `03/05`). It retains order and duplicate
records. Printable ASCII/Latin-1 text is taken at its recorded length with no
NUL terminator assumption. Non-display bytes or out-of-range lengths stay raw.
This view never interprets URL or address subrecords, follows a name, or uses
name text as a product identity. SDK: `FruInventory::recorded_management_names()`.

`fru decode <file> management-names` 只读已保存的系统名和组件名，按记录长度解码可显示的
ASCII/Latin-1，不假定 NUL 终止，保留顺序、重复记录和不可显示的原值；不解析或访问 URL、地址，
不以名称替代产品序列号或资产标签。

### FRU compatibility declarations / FRU 兼容性声明

`fru decode <file> compatibility` shows saved Base (`0x04`) and Extended
(`0x05`) records separately (FRU §18.5–6). It keeps defining vendor bytes,
entity, base code, raw start, mask bytes, order and duplicates. An unattached
Extended record is still a recorded declaration. No mask expansion,
vendor-specific interpretation, cross-record matching or equipment
compatibility decision is made. SDK: `FruInventory::compatibility_declarations()`.

`fru decode <file> compatibility` 单列 Base/Extended 历史声明，保留厂商原码、实体、代码、
掩码及重复顺序。不合并声明、不展开或解释厂商掩码，也不判定设备能否兼容或用于更换。

### FRU area metadata / FRU 区信息

`fru info <id>` sends a single Get FRU Inventory Area Info request (`0A/10`,
§34.1) for an explicit local ID. Its reported size is in bytes even for word
access, and zero is shown as reported. A successful metadata read neither
validates inventory contents nor identifies an asset; a failed one does not
prove the slot is empty. No inventory body is read. SDK: `Client::fru_info()`;
in-memory CLI: `python3 tools/fru_reserved_check.py`.

`fru info <id>` 只读指定 ID 的库存区字节数和 byte/word 访问方式，保留已报告的零。
不读库存内容，不把成功当成资产识别，也不把读取失败当成空槽。

#### Inspect a saved FRU Area Info reply

Run these commands from the SDK root to compare two synthetic direct LUN-0 replies.

```sh
moonipmi fru decode-info examples/fru_area_info/byte.rsp
moonipmi fru decode-info examples/fru_area_info/word.rsp
```

Both report 4660 bytes. The access mode changes from `byte` to `word`. The
size field is always measured in bytes. Pass one logical reply beginning with
`2c 10` and its completion code. On success the payload holds a little-endian
16-bit byte count and the access flag. The reply alone gives no FRU device ID,
asset identity or evidence of a complete inventory image. A saved nonzero
completion reports the error and leaves stdout empty.
In the SDK, `decode_saved_fru_area_info(reply)` returns `FruInfo`.
[IPMI §34.1, Table 34-2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=476) · [ipmitool 1.8.19](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_fru.c#L3272-L3276)

#### Compare a saved FRU image length

Use this command when you can identify the Area Info reply and raw image as
belonging to the same inventory record and acquisition. The packaged synthetic
pair reports eight bytes with word access and contains an eight-byte image.

```sh
moonipmi fru compare-image-length --same-record-and-capture \
  examples/fru_area_info/eight.rsp examples/fru_area_info/eight.fru
```

The command prints both byte counts and reports whether the image is
`equal`, `shorter` or `longer` than the reported size. All three outcomes
exit successfully. It measures the regular file's length without decoding its
contents. A missing file or declaration produces an error. An empty file has a
measured length of zero. Equal lengths alone cannot establish image integrity,
completeness or asset identity.

In the SDK, decode the saved reply with `decode_saved_fru_area_info`, then
call `info.compare_image_length(image.length().to_int64(), same_record_and_capture=true)`
for an image held in memory.

### Optional FRU busy restart / 可选 FRU 暂忙重读

`fru retry-busy <id>` opts into one restart after the Read FRU Data command
reports `81h` Device Busy (§34.2). It waits 30 ms, discards the incomplete
inventory, then re-reads area information and starts at offset zero for the
same local ID. Both attempts use one overall deadline and the same size
limit. Each attempt starts with the usual chunk limit and can reduce it on
`CAh`. The standard inventory read reports `81h` as an error. A successful
read is still not an atomic snapshot.
SDK: `Client::fru_inventory_with_busy_retry()`;
in-memory native check: `python3 tools/fru_busy_check.py`.

`fru retry-busy <id>` 仅在读取数据返回规范的 `81h` 暂忙时等待 30 毫秒，并在同一整体截止时间内
丢弃半成品、重新取得区信息、从同一 ID 的零偏移尝试一次。每次尝试均从常规大小开始，可在
`CAh` 时缩小分块。普通库存读取收到 `81h` 时报告错误。

## SEL enumeration / SEL 枚举

```moonbit
let info = client.sel_info()
let records = client.sel_records(max_records=256, timeout_ms=10000)
for record in records {
  if record.event() is Some(event) {
    let time = @ipmi.sel_time(event.timestamp)
    // event.threshold_description() is optional, never current sensor health.
    ignore(time)
  }
}
```

SEL info retains any version byte in the complete 14-byte layout, matching the
reference's acceptance of unknown versions. `0x51` and `0x02` are recognized by
the reference formatter; other values are metadata, not a claim of supported semantics.
`client.sel_allocation_info()` reads the optional `0a/41` allocation metadata with
a strict nine-byte response, preserving allocation units, size, free units,
largest free block and maximum record size. It is used only when advertised by
the SEL operation flags and never modifies the repository.

`client.sel_clock_time()` reads the current SEL clock with one `0a/48` request
and validates the four-byte response. It returns the raw `UInt32` for classification
with `sel_time`. The `sel time get` CLI uses the reference numeric format, including
the process timezone for absolute times, `S+` for relative times and `Unspecified`
for `0xffffffff`. A failed read produces a nonzero exit.

`sel time utc-offset` separately reads the optional current SEL offset via
`0A/5C` (IPMI v2.0 §31.11a). It prints the signed number of minutes to add to UTC
to obtain the configured local time, or `unspecified`; zero means a known
zero offset. Unsupported or invalid replies are reported. The value is not a
time zone identifier or evidence of the offset when an older event was written.
It is never applied to captured or listed SEL entries. SDK:
`client.sel_clock_utc_offset_minutes()`; synthetic CLI:
`python3 tools/sel_record_check.py`.

`sel aux-info mca|oem1|oem2` reads the selected auxiliary log's optional
metadata (`0A/5A`, §31.12), not its entries or the SEL repository. The MCA
count is unsigned and `0xFFFFFFFF` means unspecified, not zero. The OEM
layouts retain an enterprise ID and eight opaque status bytes. The raw
last-addition timestamp is classified without calendar inference for relative
time. Unsupported selectors/replies are not treated as empty logs. SDK:
`Client::sel_auxiliary_status(log)`; in-memory CLI:
`python3 tools/sel_auxiliary_check.py`.

`sel aux-info mca|oem1|oem2` 只读所选辅助日志元数据，不读取或消费日志条目、不回退到 SEL。
MCA 计数保留无符号值并区分零与未指定；OEM 的企业 ID 与八字节状态原样展示，不解释厂商语义。

`sel receiver get` reads the addressed controller's Event Receiver setting
(`04/01`, §29.2) when supported by an IPMB event generator. It distinguishes
the explicit `0xFF` generation-disabled code from a declared address/LUN and
an unrecognized encoding. The original two bytes are always visible. The
CLI does not contact any reported receiver, send an event, or change settings.
SDK: `Client::reported_event_receiver()`; in-memory CLI:
`python3 tools/sel_receiver_check.py`.

`sel receiver get` 只读控制器报告的事件接收设置，区分 `0xFF` 禁用、声明的地址和 LUN、
未识别编码，始终保留两个原始字节，不连接接收器、不发送事件或更改设置。

Defaults are 256 records and a 10-second overall deadline; allowed limits are
1..4096 records (16 bytes each) and 1..60000 ms. Repository count is checked before
entries are read. Whole-record reads use reservation zero and do not reserve,
clear, delete, add, repair or change timestamps. Empty repositories return no
records. Traversal checks record identity, repeated IDs, exact lengths, count,
and final info count/addition/erase timestamps. Changes fail without partial
results. These checks do not make an atomic snapshot; in-place changes preserving
count/timestamps may escape detection. Completion errors are surfaced, never
silently treated as empty. Failed traversal aborts the local session.

Type 0x02 exposes raw timestamp, generator, revision, sensor identity, direction,
event type and three event bytes. Revision-4 threshold transitions have names;
these are historical transitions, not a current health assessment. Unsupported
revisions and sensor-specific/OEM meanings stay uninterpreted. Every record,
including OEM types and unknown types, retains its complete 16 bytes.
`sel_time` distinguishes `0xffffffff` (unspecified), values below `0x20000000`
(relative/pre-initialisation), and Unix seconds. No timezone or fabricated date.
`event.discrete_description()` names all seven defined Physical Security generic-
discrete offsets; other revisions, sensor types, event types and offsets return
`None`. FRU identifiers and SEL event data can be private; do not log raw results by default.

SEL 信息在完整 14 字节布局中保留任意版本字节，与参考接受未知版本的行为一致。
参考格式化器识别 `0x51`/`0x02`；其他数值仅作元数据，不表示相应语义已支持。
`client.sel_allocation_info()` 通过只读 `0a/41` 获取可选分配信息，严格要求九字节响应，
保留分配单元数、单元大小、空闲单元、最大空闲块和最大记录长度；仅在操作位声明支持时调用，
不修改仓库。

`client.sel_clock_time()` 通过单次 `0a/48` 读取当前 SEL 时钟，校验四字节响应后返回
原始 `UInt32`，可用 `sel_time` 分类。`sel time get` 按参考格式显示进程时区下的绝对时间、
`S+` 相对时间和 `Unspecified`（`0xffffffff`）。读取失败时退出码非零。

`sel time utc-offset` 单独读取当前配置的 UTC 偏移，显示加到 UTC 的带符号分钟数或
`unspecified`；零表示确实配置了零偏移。不支持或回包无效时报告错误，不据此推断任何
历史条目的偏移或时区，不改变既有时间显示。

`sel compare-captures <before-file> <after-file>` takes two saved binary
captures (up to 4,096 rows each) and pairs identical 16-byte rows one-for-one.
The unmatched rows are shown in capture order, with multiplicity intact.
Matching IDs with different bytes are not paired; a row's absence does not
prove that a log entry was deleted. The result does not establish new events,
capture completeness, a shared controller, or an asset identity.
SDK: `compare_sel_captures(before, after)`.

`sel compare-captures` 逐条配对两份本地文件内完全相同的 16 字节记录，重复保留计数，
未配对记录按各自文件顺序输出。ID 相同但字节不同不配对；某侧缺少记录不证明被删除。
不据此认定新增事件、日志完整、同一设备或资产归属。

`SelRecord::oem_body()` exposes only the standard stored OEM envelope
(§32.2–§32.3). Offline `sel readraw` text can show raw timestamp and manufacturer
fields for `C0h–DFh`. `E0h–FFh` has no timestamp or manufacturer field;
apparent time bytes remain payload, and no controller is queried to supply a
manufacturer. OEM payload meaning is never inferred. Raw CSV and live SEL
formatting are unchanged.

`sel readraw` 的离线文本仅解封装标准 OEM 外层：`C0h–DFh` 显示记录的原始时间和厂商字段；
`E0h–FFh` 不含这些字段，不将载荷误读为时间，也不查询控制器补厂商。CSV 和实时输出不变。

Revision-4 Memory sensor-specific events (`0x0C/0x6F`) share the same
standard 0–10 labels as Memory SDR states, including correctable/uncorrectable
errors, parity, scrub failure and throttling. For the Spare offset, a standard
tag on Event Data 3 can additionally report a module code relative to the
sensor entity. Other offset extensions and OEM data remain raw. No label or
module code identifies an ECC algorithm, a physical DIMM or current health.

标准 revision-4 内存事件与 SDR 共用 0–10 的离散类别，如可纠正/不可纠正错误、奇偶校验、巡检
失败与节流。Spare 事件可显示单独标记的 Event Data 3 相对模块码；其他扩展及厂商数据仍原样。
不据此认定具体 DIMM、ECC 算法或当前健康。

System-level Power Unit (`0x09/0x6F`) states are separate from individual
Power Supply (`0x08/0x6F`) states. Standard Power Unit offsets 0–7 describe
the recorded condition; e.g. offset 0 is unit power-off/down, not PSU
presence. The labels do not identify the failed supply or cause any
control action. Other offsets and auxiliary bytes remain raw.

系统电源单元 `0x09/0x6F` 与单个电源 `0x08/0x6F` 不混用。前者 offset 0 是单元掉电，
不是 PSU 在位；解码不会归因到某个电源或执行操作。未知 offset 与附加字节保留原样。

Historical Drive Slot/Bay (`0x0D/0x6F`) events use the existing Compact
SDR labels for standard offsets 0–8. “Parity Check” covers consistency
checks, and “Rebuild” covers rebuild/remap in this layout. Assertion,
deassertion and opaque bytes remain separate. A recorded bay event does not
identify the current drive, prove a current array state, or initiate repair.

历史盘位/硬盘槽事件使用已有 Compact SDR 的 0–8 类别，Parity Check 含一致性检查，
Rebuild 含重建/重映射。方向与附加字节独立保留，不据旧事件认定当前硬盘、阵列或执行修复。

Processor (`0x07/0x6F`) events share the existing Compact labels for
standard offsets 0–12, including startup faults, thermal trip, throttling
and machine check categories. A category is not a diagnosis of the CPU
socket, current state or vendor-defined extension bytes.

处理器事件复用 Compact 原有 0–12 类别，包括启动故障、过热跳闸、节流及机器检查；
不据此判断具体 CPU 插槽、当前状态或厂商附加字节。

System Firmware Progress (`0x0F/0x6F`) distinguishes a reported POST error,
hang, or progress in SEL and SDR. Detailed SEL output interprets only a
standard, explicitly tagged Event Data 2 extension. Unsupported offsets,
reserved codes, OEM fields, and untagged values stay raw. A detail is
historical evidence, not a current check of firmware or hardware.

系统固件进度事件区分 POST 错误、卡住和进度。SEL 详情只解释明确标记为标准扩展的 Event Data 2；
保留未标记、保留和厂商字段原值，不当成对当前固件或硬件的确认。

Event Logging Disabled (`0x10/0x6F`) describes recorded log conditions,
including a reset/clear or a full log. The “almost full” detail can show
an explicitly tagged Event Data 3 value in the range 0–100. An absent or
invalid value is not substituted by a guessed percentage. It is historical
and does not say the current log is full or establish why two saved captures
differ. This decoder never modifies the log.

日志状态历史事件可区分记录的重置/清除、已满等。近满的百分比只来自明确标记且位于 0–100 的
Event Data 3，不补猜数值、不表示当前容量或两个快照差异的原因，也不修改日志。

For a recorded correctable machine-check logging event (offset `06h`),
the standardized omitted fields can indicate all processor sensors, or a
tagged processor code can be an entity instance or a vendor number.
OEM or reserved qualifiers remain opaque rather than selecting a known
namespace. This is historical scope, not a processor identity or current
logging policy. SDK: `SelEvent::machine_check_logging_scope()`.

可纠正机器检查日志的历史记录按标准区分所有处理器传感器、某实体实例或厂商编号。OEM 或保留
限定字节保持原值，不猜物理处理器编号、不读取或更改当前日志策略。

System Event (`0x12/0x6F`) separates an undetermined failure, an auxiliary log
event, a pending platform event filtering action (not its completion) and a
clock marker. An explicitly tagged standard clock extension reports SEL or
SDR repository clock and first or second marker. The CLI does not pair marks,
prove that clocks share a timebase, reorder entries or adjust timestamps.
An explicitly tagged auxiliary log extension displays its independent
action and log codes, preserving unknown values. Even an action reporting
that other SEL entries were added does not identify those entries or read
or clear either log. A standard-tagged PEF action byte describes all recorded
pre-action bits and preserves reserved bits. The descriptions are ordered
by bit, not by execution; an empty list only means no standard bits were
set. None of these labels triggers an action or gives an outcome. Other
extension data remain raw.

系统事件会区分未知硬件故障、辅助日志、尚未执行的 PEF 动作记录和时钟标记。时钟标记仅在标准
扩展有效时显示 SEL 或 SDR 时钟及前后标记，不配对、不假定共用时钟、不重排或校正时间。
辅助日志扩展仅显示分别编码的历史动作和日志类型，即使报告同时产生了 SEL 条目，也不自动关联，
不会读取或清除任一日志。PEF 只显示标准标签的动作准备位和保留位，顺序不是执行顺序；
无标准位不表示已执行或未执行，不发送实际操作。

Critical Interrupt (`0x13`), Button/Switch (`0x14`), and Battery (`0x29`)
keep their own sensor-specific (`0x6F`) event categories. The base descriptions
distinguish correctable, uncorrectable, fatal and degraded bus reports, a
FRU latch opening from a service request, and low battery from failure or
presence. Direction is separate; reserved offsets and extension bytes remain
raw. The stored record does not confirm a replacement, suggest that it is
safe to remove equipment, or initiate power or diagnostic operations.

历史关键中断、按钮与开关、电池事件各有独立类别。可纠正、不可纠正、致命与降级总线事件互不混淆；
锁扣打开不等于申请维护；电池低电量不等于故障或存在。保留事件方向和未解释字节；不确认实物换件、
是否适宜移除设备，也不触发电源或诊断操作。

Chip Set (`0x19/0x6F`) keeps a failed soft power-state request separate from
a thermal trip. For the former, an independently tagged Event Data 2 or 3
shows the requested state or the state at request time, respectively. Code
`0x0D` means explicit unknown only for the latter; reserved or unknown bits
are not masked into valid states. Neither field provides a current reading
or a new power command, even when the two stored codes agree.

芯片组历史事件区分软电源请求未响应与热跳闸。两个字节仅在各自有标准标签时分别显示请求状态
与当时状态；`0x0D` 只在当时状态字段表示明确未知。相同码不代表已成功切换，也不读取或控制当前状态。

Cable/Interconnect (`0x1B/0x6F`) separates connection from a configuration
error without determining reachability or cable identity. Session Audit
(`0x2A/0x6F`) distinguishes activation, deactivation, rejected credentials
and access disabled after invalid passwords. Session Audit is historical
only. No raw event bytes are interpreted as usernames, passwords, accounts
or active session IDs. Direction is separate, and reserved offsets stay raw.
SDK: `SelEvent::session_audit_kind()`.

线缆/互连事件区分连接声明与配置错误，不验证可达性；会话审计只分类历史启动、停止、凭据被拒绝或访问禁用，
不从原始事件字节提取账号、口令或活跃会话。保留单独的事件方向和保留数据。

Historical Platform Security Violation Attempt (`0x06/0x6F`) is a
separate table. Its front-panel, pre-boot and out-of-band categories are
not Session Audit events, and do not expose or test a credential. Deprecated
Watchdog 1 (`0x11/0x6F`) retains its own BIOS/OS categories, including an
expiry-only status report. Optional bytes in these historical layouts
are not interpreted as Watchdog 2 data or used to select an operation.

历史平台安全尝试分开前面板、预启动和带外类别，不等同会话审计，也不提取或验证口令。旧 Watchdog 1
保留 BIOS/OS 全部已定义类别和仅到期记录，附加字节不套用 Watchdog 2 格式，均不改变当前配置。

Platform Alert (`0x24/0x6F`) distinguishes a generated page, LAN alert,
standard PET trap or OEM SNMP trap. Generation is not delivery to a receiver.
LAN (`0x27/0x6F`) distinguishes a heartbeat report from a heartbeat loss
report, not reachability of a controller or recovery of a path. Neither
view interprets reserved bytes, sends an alert or contacts a recipient.

平台告警区分已生成的寻呼、LAN 告警、标准 PET 与厂商 SNMP 陷阱，不等于已送达。LAN 心跳与丢失
仅为记录类别，不确认当前网络可达或恢复；不发送告警、查询接收人或解释保留数据。

Boot/restart initiation, boot errors and base OS or hypervisor installation
status (`0x1D–0x1F/0x6F`) and OS stop or shutdown (`0x20/0x6F`) use separate
standard offset tables. A System Restart event can separately report the
cause code and a raw channel byte, each only with its own standard tag.
Unknown or reserved values remain raw. A stored boot event does not verify
the current boot source, restart cause or installation of a guest virtual
machine, and the reported channel does not direct a request. An OS stop with
power maintained, a graceful OS power-down and a local agent that did not complete a request
remain distinct historical labels. None reports the current power state.

启动/重启开始、引导错误、宿主 OS 或虚拟化管理程序安装的类别表独立。系统重启事件按各自标准标签
展示原因与原始通道，不处理保留字段，不确认当前启动介质、原因或虚拟机来宾安装，也不选路。
主机仍通电的 OS 停止、OS 正常关机以及本地代理未完成关机请求是不同的历史记录，不表示当前电源状态。

Standard Slot/Connector events (`0x21/0x6F`) are separate from Drive Slot
events (`0x0D/0x6F`). The extension can report a slot type and a number, each
only if its own byte is tagged as standard. Reserved types retain raw codes.
These fields do not identify assets, map physical slots, or authorize any
action. A reported identify indication is not an identify command.

通用槽位/连接器历史事件与硬盘槽事件分开。槽类型与编号只在各自字节标记为标准扩展时显示，保留
未识别码；不能据此识别资产或映射实际槽位。记录到的定位指示不是定位指令。

System ACPI Power State (`0x22/0x6F`) distinguishes working, sleep, soft-off,
mechanical-off and explicitly reported unknown. It does not interpret
reserved offsets or treat a device D-state, stored system state or ambiguous
sleep category as a confirmed current system power state.

系统 ACPI 电源状态区分工作、睡眠、软关机、机械断电与明确报告未知；不会将设备 D 状态、保留码或
历史睡眠类别当成已确认的当前系统电源状态。

Watchdog 2 (`0x23/0x6F`) decodes recorded expiry, action and interrupt
categories. A standard, explicitly tagged Event Data 2 field supplies
independent interrupt and timer-use codes; an unknown nibble remains raw.
OEM payloads are not interpreted. The historical event does not probe,
reset or describe the current watchdog configuration.

Watchdog 2 历史事件可显示到期、动作和中断类别。只解释明确标记的标准 Event Data 2 的
中断和计时器用途，未知半字节保留原值；不解释厂商载荷、不查询或改变当前看门狗。

Management Subsystem Health (`0x28/0x6F`) distinguishes a deliberately
offline controller from error-related unavailability and separates sensor
and FRU failures. A tagged affected sensor number describes the sensor
reported in the event data. With a standard IPMB generator, a tagged logical
FRU failure describes the reported ID and LUN within the event controller.
A tagged physical FRU failure describes a separate seven-bit address, access
LUN and private-bus field. Zero in the bus field leaves the bus unresolved.
The SDK exposes `reported_logical_fru_failure()` and
`reported_physical_fru_failure()` on `SelEvent`. `sel readraw` text displays
these fields for recognized reports. Software generators, reserved layouts
and untagged fields retain the raw bytes in the existing views.
Historical asset identity still requires a contemporaneous FRU image
and capture provenance. [IPMI E7 Table 42-3](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=545)

管理子系统历史健康状态区分主动离线和故障不可用，以及传感器和 FRU 故障。受影响传感器编号
来自事件数据。生成器为标准 IPMB 地址且扩展字节具备标准标签时，逻辑故障显示该控制器记录的
FRU ID 和 LUN，物理故障显示单独的七位地址、LUN 和私有总线字段。总线字段为零时保留其
作用域未明。软件生成器、保留编码或未标记字段仍保留原始字节。历史资产归属仍需要同期 FRU
镜像和采集来源证据。

Version Change (`0x2B/0x6F`) separates detection, incompatibility and
invalid-version events from results. Only the two result offsets interpret
assertion/deassertion as success/unsuccessful. A standard tagged type can
identify a reported firmware or FRU change category, not the actual firmware
version or an inventory replacement. Untagged and OEM details remain raw.

版本变化事件区分检测、不兼容、无效版本和执行结果。只有结果类按断言方向显示成功或不成功；标准
变化类型不代表实际版本或库存更换，未标记与厂商载荷仍保留原值。

FRU State (`0x2C/0x6F`) distinguishes activation/deactivation stages from
communication loss and a reported uninstalled state. A tagged Event Data 2
byte keeps separate cause and previous state codes. The same previous and
new code cannot establish the previous state; a reserved code remains raw.
These historical states neither establish present asset identity nor drive
FRU commands, and do not change how saved presence or FRU data are joined.

FRU 状态历史区分激活/停用阶段、通信丢失与报告未安装。只有明确标记的 Event Data 2 才提供
原因和前态；同码不能证实前态，保留码只展示原始值。历史记录不推断当前资产、不发送 FRU 命令，
也不改变已存占位与 FRU 数据的关联规则。

默认最多 256 条、整体 10 秒；范围为 1..4096 条（每条 16 字节）与 1..60000 毫秒。
读取前先检查记录数。完整记录使用零预留 ID，不执行预留、清除、删除、添加、修复或改时间。
空仓库返回空数组。检查记录身份、重复 ID、长度、数量，以及结束时的信息计数/添加/删除时间。
变化即失败，不返回部分结果；这不是原子快照，同数量/时间戳的原地变化可能无法检测。
完成码错误直接暴露，不当作空仓库。遍历失败会关闭本地会话。

标准 0x02 记录暴露原始时间、生成器、版本、传感器身份、方向、事件类型与三字节事件数据。
版本 4 的阈值转换有名称，它表示历史事件而非当前健康状态。不解释其他版本或传感器专有/OEM 语义。
OEM 和未知记录仍完整保留 16 字节。`sel_time` 区分未指定 `0xffffffff`、初始化前相对时间
（小于 `0x20000000`）和 Unix 秒数，不编造日期或时区。`event.discrete_description()`
命名全部七个已定义 Physical Security 通用离散偏移，其他版本、传感器类型、事件类型和偏移返回 `None`。
FRU 标识和 SEL 数据可能敏感，默认勿记录原始内容。

## Restricted diagnostic CLI / 受限诊断 CLI

`fru print` collects the assets of one controller. It prints the built-in heading
and reads ID 0 if Get Device ID advertises FRU inventory support. It then walks
up to 64 SDR records in order. Each local logical inventory locator contributes
its ID, printable ASCII or Latin-1 name and decoded fields, including product name, serial number and asset
tag when supplied. A locator for ID 0 is already covered. Two locators with the
same nonzero ID each get their own heading and read.

Eligible locators use address `20h`, channel, LUN and bus zero, and either device
type `10h` with modifier 0 or 2, or type `08h`–`0Fh` with modifier 2. The
command uses a 10-second overall deadline and the existing 8192-byte per-FRU
limit. An empty repository requires only its info read. With no eligible FRUs,
the command still prints the built-in heading and succeeds.

A nonzero Get FRU Inventory Area Info completion prints the reference
`Device not present` diagnostic under the corresponding heading. Listing
continues and the last eligible entry sets the exit status. A later local ID 0
locator counts as successful without a second read. Repository, transport and
inventory-data errors stop the operation before stdout. The per-ID SDK method
`fru_inventory_result` returns the Area Info completion code for callers that
need to continue through a list.

`fru print/list <id>` requires an explicit local FRU ID and never performs SDR
locator discovery or bridging. It prints BCD Plus and ASCII fields as text and
type-0 binary fields as lowercase hex. This applies to the named and nonempty
Extra fields in validated Chassis, Board and Product areas. A zero-length field
produces no line regardless of the area's language. Other fields and subsequent
local locators still appear. The CLI also prints
the standard chassis type and reference manufacturing time. Byte and word access use the existing bounded
whole-inventory reader. Unsupported encodings and malformed areas fail before
stdout.

`fru read <0..254> <new-file>` reads the inventory for a single explicit local
ID and saves the unchanged image. Get FRU Inventory Area Info supplies the total
byte length. Read FRU Data advances by the bytes actually returned, honoring
byte or word offsets. The command uses the existing 8192-byte and ten-second
limits. It checks the complete image with the SDK inventory parser before
creating an owner-only file. An existing destination is refused, and a read or
validation error leaves the destination untouched. The saved bytes match the
complete-image output of ipmitool 1.8.19 on the byte- and word-access fixtures.
[IPMI E7 §§34.1–2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=477)

Use `fru decode` to inspect the image and `fru compare-identity` with two
separately saved images to compare readable serial numbers and asset tags.
`fru inspect-slot` also accepts the image alongside the same snapshot's SDR
and logical replies. The application remains responsible for associating the
files with the correct slot and capture time. The SDK's `FruInventory.raw`
contains the original image bytes.

`fru read <0..254> <新文件>` 只读取指定的本地 FRU，按设备声明的长度和字节或字访问方式
完整采集。沿用 8192 字节和十秒上限，校验通过后才将原始镜像存为仅所有者可访问的新文件。
已有目标、采集中断或校验失败均报错。用 `fru decode` 查看一份镜像，用
`fru compare-identity` 核对两份镜像的序列号和资产标签。槽位复盘还需要同一期的 SDR 和逻辑回复，
文件间的归属由调用者确认。

`fru power <id>` uses the same bounded whole-inventory read for a single
explicit local ID. It reports the advertised capacity, optional peak ratings
and hot-swap flag; it does not measure power, prove present health or
perform SDR discovery, bridging or writes. More than one PSU record is printed
in on-device order. An absent record is not a zero-watt supply; malformed
power records fail without partial output. Replay with
`python3 tools/fru_power_check.py`.

`fru rails <id>` lists DC output and load records in inventory order, with
signed nominal millivolts and currents normalized to milliamps. Extended records
specify 10 mA or 100 mA current steps. Output number zero is unspecified and
only output records have a standby flag. Voltage-limit bytes remain raw in the
SDK; this view does not make a compatibility decision or query live readings.

`fru decode <file> [inventory|power|rails]` uses these decoders on an existing
local binary FRU image up to 65535 bytes. The default view is inventory; power
and rails show advertised MultiRecord data. There are no credentials, device
IDs, hardware connections, file writes or inferred asset-to-event links.
Checksum and format errors fail without partial output. Pass the normal native
CLI executable to `python3 tools/fru_file_check.py` to replay synthetic files.

`fru reassemble <file> [raw]` checks one saved Area Info / Read FRU Data series
(IPMI §§34.1–2) before displaying the same inventory fields. Its local
`MFI1` wrapper starts with the 1-byte Area Info request (device ID),
and then each Read pair starts with its original 4 request-data bytes.
Both kinds of request are immediately followed by a little-endian 16-bit
reply length and the reply beginning with its completion byte. Do not
include a transport header or any other command. The assembler checks one
device ID, byte/word access, actual short progress, the exact declared
size and the finished FRU checksums. It will not join interrupted attempts
or treat busy as missing inventory. The final `raw` emits only the complete
validated image on stdout for `fru decode` or `fru inspect-slot`.
The command does not create files, retry, follow a locator, contact a device
or establish the saved image's origin.
SDK: `decode_fru_read_capture(bytes)`.
The [pinned in-memory FRU comparison](IPMITOOL_REFERENCE.md#saved-fru-reference)
checks complete synthetic byte-access images and the no-image exit difference
for a saved Area Info failure, without connecting to a device.

`sel` and `sel info` print every base field, including computed percentage,
capability timestamps and supported-command text. If allocation information is
advertised, the CLI also issues read-only `0a/41` and prints all five allocation
fields before writing stdout. Allocation completion failures therefore produce
no base-info output, unlike the reference's already-printed prefix. `sel list`
buffers the bounded traversal and its final repository consistency check. It
supports revision-4 threshold transitions with absent or standard-tagged
trigger data. A tagged threshold with the reading marked unspecified (`FFh`
in Event Data 2) still yields its recorded transition. Use `sel get` or
`sel readraw` to see the original bytes. List rows show the transition alone.
[IPMI E7 Table 29-6](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=434)
List also supports
standard generic discrete codes `0x02..0x0C`, defined Physical Security,
Entity Presence and Power Supply base offsets, and raw timestamped/non-timestamped
OEM layouts and both text and `-c` CSV. Unsupported revisions, event meanings, threshold extensions and Linux panic
records fail without partial output. An empty
repository prints `SEL has no entries` to stderr and exits successfully.

`sel list first N` stops after the selected prefix, and `sel list last N`
validates the complete bounded traversal before rendering the tail. Both retain
repository order. Both `list` and `elist` accept a single signed count.
For example, `sel list 2` selects the first two entries, `sel list -2` selects
the last two, and zero selects all entries. The 256-entry limit on the
advertised size and final consistency check still apply. The SDK prefix API is
`Client::sel_first_records`. Reproduce in memory with `python3 tools/sel_selection_check.py`.
Add `--reference-profile` and the path to a [pinned reference profile](IPMITOOL_REFERENCE.md)
to compare positional-count output against the ipmitool 1.8.19 handler.

`sel elist` can add a `current SDR` label when the event's local generator,
sensor number, sensor type and event type select a single current SDR sensor.
For a shared Compact SDR, the number selects one member of the declared range
and the SDK derives its name from the stored modifier. Full and Compact names
use the same validation as `sdr get`, including supported zero-padded
16-byte ID fields. Overlapping or unsupported matches keep the numeric
identity. In CSV, the label uses the existing sensor column.
The extended view also shows valid sensor number `0x00`; basic list keeps
its existing formatting. This is
current metadata, not a historical part identity; there are no live sensor
values or FRU reads. Incomplete SDR acquisition (including more than 64 SDRs)
is an error, not a partial selection. Basic `sel list` does not query SDR. Standard Entity
Presence events are described in either mode. Generic labels use the base
offset from [IPMI v2.0 rev. 1.1 E7 Table 42-2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf),
not optional auxiliary values or present health. Unsupported offsets are not
guessed; `sel get` and `sel readraw` retain the complete original bytes.
Power Supply type `0x08` describes base states including input loss and
configuration errors, without guessing whether power was AC or DC. The SDK's
`psu_configuration_issue()` and detailed text decode the five defined
configuration reasons only when Event Data 3 is marked as a sensor-specific
extension. Reserved or vendor bytes stay raw; basic list and CSV do not
infer a reason. Replay the labels in memory with `python3 tools/sel_label_check.py`.
Add `--reference-profile <profile.json>` to compare the two fixed-length SDR
name cases and six mixed-history views with ipmitool 1.8.19. The mixed
fixture includes relative and unspecified times, a missing SDR match and
both timestamped and untimed OEM rows. The pinned extended output shows
`Reading 0` for its unspecified trigger reading. MoonIPMI displays the
recorded transition and labels any match as current SDR metadata.
[IPMI E7 Full and Compact SDR layouts](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=557)

`sel get <id>` issues one Get SEL Entry for an exact ID in 1..65534. It checks
that the complete reply contains that ID and prints the raw 16-byte record with
supported standard fields, without SDR/FRU reads or asset attribution. Text
labels the stored timestamp class as relative, Unix seconds or unspecified,
retaining the numeric raw value and never inventing a relative calendar date.
For a defined threshold event, detailed text displays the tagged trigger
reading and threshold as raw bytes. With the threshold tagged and Event Data 2
marked unspecified as `FFh`, the text displays the raw threshold alone.
An explicitly tagged `00h` is a recorded zero. `threshold_samples()` remains
the SDK view for events with a tagged reading. These details are historical
raw values. The detailed text and `generic_context()` also show
defined previous-state and severity offsets when a generic discrete event
explicitly tags that context. These do not identify current health; unknown,
reserved and OEM bytes remain raw. `-c` prints one ID/type/raw-bytes row; unrecognized record types remain raw. Reproduce
in memory with `python3 tools/sel_record_check.py`.

`sel writeraw <new-file>` collects up to 256 SEL entries within ten seconds.
It follows the next-record IDs and saves each original 16-byte record in
repository order, including OEM and unrecognized types. It creates an
owner-only local file after validating the full read and rechecking the
repository metadata. An empty SEL creates no file, an existing destination
is refused, and a failed read leaves no partial export. The command reports
the saved count on success. Use `sel readraw` to interpret the file offline.
[IPMI E7 §31.5](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=453)

`sel writeraw <新文件>` 在十秒内按仓库顺序采集最多 256 条 SEL，每条保留原始 16 字节，
包括 OEM 和未识别类型。完整读取并复核仓库元数据后才创建仅所有者可访问的本地文件。
空仓库不生成文件，已有路径拒绝覆盖，采集失败不留下部分文件。用 `sel readraw` 离线复盘。

`moonipmi [-c] sel readraw <file>` opens a local regular file, not a BMC
session. It accepts up to 4096 consecutive 16-byte records, the binary framing
read by [ipmitool 1.8.19](https://github.com/ipmitool/ipmitool/blob/IPMITOOL_1_8_19/lib/ipmi_sel.c#L2511-L2548).
It preserves file order, duplicate IDs and raw bytes, including unsupported
types. A trailing partial record is an error and no rows are printed. No
password, SDR or FRU data is used. Text adds a recorded generator source to the
`sel get` details for revision-4 records with defined source fields. CSV
keeps the raw record format. The SDK entry is `decode_sel_capture`.
Pass the native CLI executable to `python3 tools/sel_readraw_check.py` to
replay synthetic local files without a session.
For the standard entity-presence fixture, the
[pinned offline handler comparison](IPMITOOL_REFERENCE.md#saved-sel-reference)
checks six nonempty files and records the difference in stderr for an empty
file. It does not start the upstream full CLI or open an interface.

`SelEvent::generator_source()` distinguishes the recorded 7-bit IPMB address
and LUN from a 7-bit system software ID. Both carry the recorded ingress
channel. Channel zero has several meanings in the standard. Unsupported
revisions and reserved field layouts yield no decoded source. The original
`generator_id` stays available. [IPMI E7 Table 32-1](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=460)

`sel readraw` 的文本显示可解码的 revision 4 生成器来源，区分 7 位 IPMB 地址及 LUN
与系统软件 ID。通道字段描述接收事件的通道，零值有多种标准来源。SDK 的
`SelEvent::generator_source()` 对旧版本或带保留字段的记录返回空，原始 `generator_id` 保留。

`sel readraw --json <file>` writes one `moonipmi.saved-sel/v1` object
with `record_count` and rows in file order. Each row carries its original
16 bytes as hex, numeric record ID and type, and an explicit record kind.
When available, timestamp contains the stored number and its type
(`relative`, `unix_seconds` or `unspecified`). Standard events can
carry a recognized description; unknown descriptions and unavailable
timestamps are null. OEM/reserved bytes are retained without vendor
interpretation. An empty saved file yields zero rows with no diagnostic in
this mode; the default text/CSV behavior is unchanged. Incomplete records
fail without JSON. Do not combine `--json` with `-c`. These are not
current state, sensor/asset correlation or verified capture origin.

`sel readraw --json <file>` 按原保存顺序输出一份对象，包含条数、逐条原始 16 字节十六进制、
数字记录号、类型和记录分类。存在时间戳时保留数值和分类，不校准时钟；未识别说明及缺失时间戳
为 `null`。OEM/保留字节不解释。空文件是空列表且无提示，默认文本/CSV 行为不变。
条目截断时不输出 JSON，`--json` 不与 `-c` 混用，不关联传感器或资产，也不证明来源。

`sel readraw --json-with-source <file>` selects `moonipmi.saved-sel-source/v1`.
It retains the v1 record fields and adds `event.generator_source` to each
standard system event. The source has one of these shapes.

- `{"kind":"ipmb","address_7bit":17,"channel":1,"lun":2}`
- `{"kind":"system_software","software_id":17,"channel":0}`
- `null` when the generator format cannot be decoded

OEM and unrecognized records keep `event: null`. The original
`event.generator_id`, file order and record bytes are preserved. The source
describes the generator fields stored in the archive. Origin and historical
FRU identity still require separate evidence. Select either JSON format by
itself. `--json` continues to emit `moonipmi.saved-sel/v1` with its original
field set.

`sel readraw --json-with-source <file>` 选择独立的 `moonipmi.saved-sel-source/v1`。
标准事件新增 `event.generator_source`，显示 IPMB 地址、通道和 LUN，或系统软件 ID 和通道。
无法解码时该字段为 `null`，OEM 及未识别记录的 `event` 仍为 `null`。原始记录、生成器编号
与顺序均保留。历史资产归属需要独立证据。普通 `--json` 继续输出字段形状原样的 v1。

`sel ereadraw <sel-file>` displays the saved SEL text. To add annotations,
pass `sel ereadraw --same-controller-and-batch <sdr-file> <sel-file>` with
the matching saved SDR. The flag is the caller's declaration based on
independent capture evidence. A revision-4 local LUN-0 event can carry a
`Saved SDR name` when its recorded generator, sensor number, sensor type and
event type match. Full, Compact and unshared Event-Only records use the same
name validation as `sel elist`. Shared Compact members resolve by their
declared number range. Reused local numbers and duplicate display names leave
the event unannotated. The result retains its raw SEL record and describes
the declared capture metadata. Historical asset identity requires separate
evidence. The command accepts local files and emits text.

`sel ereadraw <sel-file>` 显示保存的 SEL 文本。调用者已独立确认控制器及采集批次时，
可用 `sel ereadraw --same-controller-and-batch <sdr-file> <sel-file>` 加载同期 SDR。
仅为生成器、传感器编号及类型均可唯一匹配的本地 LUN 0 事件标注 `Saved SDR name`。
共享 Compact 按声明的编号范围解析成员。编号或显示名称冲突时保留原事件。
标注描述调用者声明的同期元数据，历史资产身份需独立证据。

<a id="ipmitool-sel-migration"></a>

#### Review an ipmitool 1.8.19 SEL archive / 复核 ipmitool 1.8.19 SEL 档案

```sh
moonipmi sel readraw archive.sel
moonipmi sel readraw --json archive.sel
```

Keep the original file and record its producing tool and version. In the
synthetic comparison on macOS arm64 and Linux x86_64, ipmitool 1.8.19 saved
the standard and untimed OEM records byte-for-byte. For timestamped OEM
records (`0xc0`–`0xdf`), ipmitool reverses the three bytes at record offsets
7–9 when it decodes the Get SEL Entry reply. `writeraw` writes the resulting
event structure. Its offline reader prints these three bytes in stored order.
[Reply decoding](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sel.c#L1715-L1723),
[binary writing](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sel.c#L2349-L2355),
[OEM display](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sel.c#L1842-L1858)

In the sample, the reply contained `34 12 00`. The ipmitool file contains
`00 12 34`, and its offline handler displays `001234`. MoonIPMI text and the
SDK's `manufacturer_raw` from `SelRecord::oem_body()` interpret the stored
field as little-endian and yield `0x341200` from that file. CSV, JSON `raw_hex` and
the SDK's `SelRecord.raw` preserve the saved bytes. JSON also keeps the record
kind and timestamp. Both archives lack a producer marker. To check a
manufacturer number, consult the known producer's display or a preserved
Get SEL Entry reply. Treat the field as unverified when provenance is unknown.
`sel compare-captures` reports the two encodings as different rows even when
they came from the same event.

保留原档案并记录导出工具和版本。在 macOS arm64 与 Linux x86_64 的合成对照中，
ipmitool 1.8.19 的标准记录和无时间戳 OEM 记录逐字节吻合。带时间戳的 OEM 记录
（`0xc0`–`0xdf`）在解析 Get SEL Entry 回复并填入事件结构时反转偏移 7–9 的三个厂商字节，
`writeraw` 写入该结构，离线处理器按存储顺序显示。样本回复中的 `34 12 00` 在参考档案中
是 `00 12 34`，其离线输出为 `001234`。MoonIPMI 文本和 SDK `manufacturer_raw` 按小端读取
该字段，得到 `0x341200`。CSV、JSON 的 `raw_hex` 和 SDK 的 `SelRecord.raw` 保留档案字节，
JSON 同时保留分类和时间戳。两种档案都没有来源标记。确认厂商需要已知的导出来源或保留的
Get SEL Entry 回复。来源未知时将厂商视为未核实。`sel compare-captures` 会将同一事件的两种
编码视为不同记录。

`sel decode-entry <request-file> <reply-file> [raw]` checks one previously saved
direct LUN-0, whole Get SEL Entry exchange (IPMI §31.5). Use logical
NetFn/LUN and command bytes followed by request data, or by completion
and response data, respectively. Do not include transport framing.
The displayed first/last selector and reported next ID are distinct from the
returned record's ID. Wrong headers, nonzero completions, partial reads or
inconsistent IDs fail without a record or retry. No device or other capture
is consulted, and matching fields do not prove an entry's origin. The
final `raw` emits exactly the validated 16-byte record, without the
reported next ID, in the format used by `sel readraw`.
SDK: `decode_saved_sel_entry(request, reply)`.

#### Check a saved SEL entry chain

From the SDK root, run the native CLI on the two pairs bundled with the
synthetic empty-slot example. Supply each saved request immediately followed
by its saved reply, in acquisition order.

```sh
d=examples/sel_entry_chain
moonipmi sel decode-entry-chain --same-log-and-batch \
  "$d/first.req" "$d/first.rsp" "$d/last.req" "$d/last.rsp"
```

The example lists record IDs `0x0021`, then `0x0017`. Under
[IPMI §31.5, Table 31-5](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=453),
the first request selects `0x0000`, each later request selects the previous
reply’s next ID, and the final reply reports `0xffff`. A request that selects
`0xffff` directly can retrieve the last entry as a standalone read. It cannot
establish that the other entries were included.

Supply 1–4096 whole-entry pairs. The caller declares a common log and batch.
The links alone cannot establish origin, clock continuity or an atomic snapshot.
For the original 16-byte rows, insert `--raw` immediately after the declaration.
The command validates the entire chain before writing any rows. Its raw output
can be read by `sel readraw`. In the SDK, pass the ordered byte pairs to
`decode_saved_sel_entry_chain(exchanges, same_log_and_batch=true)`.

#### Inspect a saved SEL clock and UTC offset

From the SDK root, pass the two saved direct LUN-0 logical replies in command
order. Each starts with the response NetFn/LUN and command (`2c 48` for the
clock, `2c 5c` for the offset), then the completion code and command data.

```sh
moonipmi sel decode-time examples/sel_entry_chain/time.rsp examples/sel_entry_chain/utc-offset.rsp
```

The example reports raw clock `0x6553f100` (1700000000 seconds since
1970-01-01 in SEL local time) and a declared UTC-to-SEL offset of −330 minutes
(`0xfeb6`). The clock range `0x00000000` through `0x20000000` is relative
to SEL device initialization. Clock value `0xffffffff` is invalid or
unspecified. A zero offset explicitly reports zero minutes, while `0x07ff`
means unspecified. Each reading describes its own saved reply. A historical
event's offset and time zone require separate evidence.

#### Inspect a saved SEL Info reply

```sh
moonipmi sel decode-info examples/sel_entry_chain/zero-overflow.rsp
```

The example reports zero entries and a set overflow flag. The device reports
that events were dropped for lack of space. Counts and flags alone cannot
establish whether a saved log is complete. The input is one direct LUN-0
logical reply beginning with `2c 40`, followed by its completion code and
command data. A failed reply reports its completion code and produces no
summary. SDK consumers can use `decode_saved_sel_info(bytes)` and
`SelInfo::overflow_reported()`.

Free space is an exact byte count through 65534. The value `0xffff` reports
at least 65535 bytes. For the most recent addition, `0xffffffff` means
either no entry was ever added or the retained time was lost. For the most
recent erase it means an invalid or unspecified time. Both fields preserve
seconds relative to SEL initialization from zero through `0x20000000`
inclusive. Later valid timestamps are shown as local epoch seconds with no
assumed UTC offset. ipmitool 1.8.19 displays an all-zero add or erase time as
unavailable. This saved view reports the recorded zero in the relative range.
[Get SEL Info, §31.2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=450)
· [Timestamp format, §37](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=518)
· [ipmitool 1.8.19](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sel.c#L1546-L1581)

#### Compare the reported SEL count with saved entries

From the SDK root, compare a saved Get SEL Info reply with the whole-entry
pairs in acquisition order. The caller declares that all files refer to one
log and one acquisition batch.

```sh
d=examples/sel_entry_chain
moonipmi sel compare-entry-count --same-log-and-batch \
  "$d/info.rsp" "$d/first.req" "$d/first.rsp" "$d/last.req" "$d/last.rsp"
moonipmi sel compare-entry-count --same-log-and-batch "$d/zero-info.rsp"
```

The first command prints 2 reported entries, 2 saved entries and `equal`.
The second prints the reported zero and identifies the missing attachment.
It produces no saved count or comparison. If pairs are supplied, every pair
must belong to a complete chain, including when the reported count is zero.
An unequal comparison prints both counts and exits 0. A nonzero report without
a chain, an incomplete chain, or a failed Get SEL Info reply exits 1 with
empty stdout. A failed reply retains its completion code.

Use a direct LUN-0 binary reply beginning with `2c 40`, followed by its
completion code and command data. The request has no selector. The SDK reads
the 16-bit little-endian count and returns `ReportedZeroOnly` or
`Compared(reported~, saved~)` from
`compare_saved_sel_entry_count(info_reply, exchanges, same_log_and_batch=true)`.
Count equality alone cannot establish origin, clock continuity or an atomic
snapshot. [IPMI §31.2, Table 31-2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=450)

The CLI does not implement cross-device FRU discovery or bridging or arbitrary SEL filters,
full vendor event tables, time changes, clear/delete/
add, file export or any mutation. Acquisition differences are explicit: FRU uses
whole-inventory reads rather than the reference's per-area reads, and valid short
FRU progress can succeed here while the reference reports an offset error and
retains partial output. Output matches are not marked as identical request flows.

`fru print` 输出当前控制器的资产清单。命令先显示内建 FRU 标题，设备声明支持 FRU 时读取 ID 0，
再按仓库顺序处理最多 64 条 SDR 记录。每个本地逻辑 FRU 显示可打印的 ASCII 或 Latin-1 定位名称、ID 和实际提供的产品名、
序列号及资产标签。重复的非零 ID 按各自的名称分别读取，ID 0 的定位记录不重复读取。
清单只访问地址 `20h`、通道/LUN/总线均为零、类型和修饰符符合上述条件的逻辑 FRU。
整次操作限时 10 秒，每个 FRU 最多 8192 字节。没有任何符合条件的 FRU 时，仅显示内建标题，退出成功。

FRU 区域信息命令返回非零完成码时，在对应标题下显示参考诊断并继续，最后一个符合条件的条目决定退出码。
如果该条目是 ID 0 的定位记录，则按成功处理。仓库、传输或库存数据错误会终止整次操作，报告错误且不输出部分清单。

`fru print/list <id>` 必须显式指定本地 FRU ID，不执行 SDR Locator 发现或桥接。
已校验的 Chassis/Board/Product 区域省略零长度字段，不因区域语言中断其余字段或后续定位记录。
BCD Plus、可打印 ASCII 和压缩 6 位 ASCII 显示为文本，
type-0 二进制字段显示为小写十六进制。输出包括非空 Extra 字段、标准机箱类型和参考制造时间。
byte/word 访问沿用有界整仓读取；不支持的编码和畸形区域在 stdout 前失败。
`fru read <id> <新文件>` 保存完整且通过校验的原始镜像。`fru power <id>` 仅用有界读取获取指定本地
FRU 的额定容量、可选峰值和热插拔标志。
结果并非当前功耗或健康状态；没有该记录不会报告为 0 W，记录格式错误时不会输出部分结果。
`fru rails <id>` 按库存顺序读取 DC 输出和负载的普通与扩展记录，输出标称电压（有符号 mV）、
电流范围（mA）及纹波。输出编号为 0 时表示未知，仅输出记录有待机标志；不判断实时状态或兼容性。
`fru decode <file> [inventory|power|rails]` 对已保存的本地 FRU 二进制镜像使用同一解码器（最多 65535 字节），
默认显示库存字段。无需凭据、不访问设备或改写文件、不推断设备 ID，不把文件内容自动归因到历史告警。

`fru reassemble` 另核对 `MFI1` 封装内保存的一次 Area Info 及多段 Read FRU Data。
按一次声明的 byte/word 模式、同一设备 ID 与有效短读的实际进度拼接；尺寸、校验和需正确。
失败、忙状态、改号或断开的读取不输出，也不联结两次尝试；不访问设备、不声称来源已验证。

`sel` 与 `sel info` 输出全部基础字段，包括计算的百分比、能力时间和支持命令文本。
声明分配能力时，还通过只读 `0a/41` 获取全部五个分配字段，然后才写 stdout；分配完成码失败时
不输出基本信息，与参考已输出的前缀不同。`sel list` 缓存有界遍历及最终仓库一致性检查，
支持 revision-4 阈值转换。阈值有标准标记且读数字节为未指定的 `FFh` 时也保留该事件的转换描述。
原始数据可用 `sel get/readraw` 查看。列表还支持通用离散 0x02..0x0C、全部已定义 Physical Security
偏移、实体在位和电源基础事件、带/不带时间戳的原始 OEM 布局及文本/`-c` CSV。不支持的版本、事件语义、附加数据和 Linux panic 记录均不输出部分清单。
空仓库在 stderr 输出 `SEL has no entries`，成功退出。

`sel list first N` 只读取所选前缀；`sel list last N` 校验完整遍历后输出尾部。
两种方式都按仓库顺序输出。`list` 和 `elist` 也接受单个带符号计数。
例如 `sel list 2` 选前两条，`sel list -2` 选最后两条，零表示全部。
仓库一致性检查和 256 条记录上限继续适用。
`python3 tools/sel_selection_check.py` 可用进程内合成响应复验。
加 `--reference-profile` 和[固定版本对照配置](IPMITOOL_REFERENCE.md)的路径可核对 ipmitool 1.8.19 的输出。

`sel elist` 仅为生成器、传感器编号、传感器类型和事件类型均可唯一匹配的本地事件追加
`current SDR` 名称。共享 Compact SDR 按声明的编号范围及名称修饰符解析成员。
候选重叠或无法解析时只显示数字编号（包括 0x00）。CSV 在既有传感器栏显示该标注。
不读取当前传感器值或 FRU，也不据此判断历史部件身份。SDR 读取失败（包括超过 64 条）不输出部分结果。
普通 `sel list` 不查询 SDR；两者都解释标准实体在位事件。

`sel get <id>` 通过一次 Get SEL Entry 读取指定 ID（1..65534），校验响应的记录身份和长度。
输出完整的 16 字节原始记录和能识别的标准字段，不查询 SDR/FRU 或推断资产归属。详细文本保留原始时间值，
分开标注相对时间、Unix 秒和未指定，不把相对时间当成日期。CSV 只输出 ID、类型和原始字节。
电源配置事件的详细文本只在第三事件数据字节被标记为标准扩展时显示已定义原因；厂商或保留编码保持原样。
阈值事件显示明确标记的原始触发读数和阈值。阈值有标记且读数字节为未指定的 `FFh` 时，详情只列
原始阈值。带标记的 `00h` 保留为实际记录的零。`threshold_samples()` 用于带读数标记的事件。
通用离散事件也只在标准标记录入时显示已定义的历史前状态和严重度，不推断现在的健康状态。

`moonipmi [-c] sel readraw <file>` 不建立会话、不要凭据，只接受本地普通文件。最多读取 4096 条
连续的 16 字节记录，按文件顺序保留重复 ID 和无法识别的原始字节；末尾短记录导致整个操作失败。
文本和 CSV 复用 `sel get` 格式，不查询当前 SDR/FRU，也不推断历史归属。
`sel decode-entry` 另可核对两份已保存的直连 LUN 0 Get SEL Entry 整条请求和响应。
分别显示首/末选择器、响应声称的下一项和实际返回记录的 ID。错头、错误完成码、分片或 ID
不一致均不输出，不重试或联查其他捕获；报文字段匹配不证明来源。

本 CLI 不支持跨设备 FRU 发现或桥接、SEL 任意筛选、完整厂商事件表、
时间修改、clear/delete/add、文件导出或任何修改。采集差异明确保留：FRU 使用整仓读取而非参考按区域读取，
有效短读在本库可成功，而参考报告 offset 错误并保留部分输出；输出一致不标记为请求流程一致。

## Reproduction and evidence / 复现与证据

```sh
moon test --target native --deny-warn
moon build --target native --deny-warn
python3 tools/diagnostics_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/examples/diagnostics/diagnostics.exe \
  --output _build/diagnostics-comparison.json
python3 tools/diagnostics_check.py --cli \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/diagnostics-cli-comparison.json
```

The loopback-only suite-17 fixture uses public synthetic credentials and fixed
chassis, board/product FRU and three SEL records. Actual ipmitool 1.8.19 runs
`chassis status`, `chassis restart_cause`, read-only raw capability/entry queries,
`fru print 0` in both byte/word modes, and `sel info`/`sel list`. The focused checker
also exercises short FRU progress, malformed count/checksum, size/record limits,
SEL cycles/identity/count/change/completion failures, empty SEL and slow-drip
whole-operation timeouts. It asserts no partial output and the client command
allowlist. The earlier CI workflow included the pinned reference build and diagnostics
on both Linux and macOS. The [current offline workflow](QUICKSTART.md#offline-review)
uses recorded ipmitool output for the inventory replay.
Build the profile first using [P1 instructions](IPMITOOL_REFERENCE.md); that page distinguishes 24 differential projections from 62 total executions.
No real BMC, hardware compatibility certification or security audit is implied.

本机模拟器使用公开合成凭据、固定机箱/主板/产品 FRU 和三条 SEL。实际 ipmitool 1.8.19
运行上述只读命令，包括字节/字 FRU 对照。另验证有效短读、坏计数/校验和、总量限额、
SEL 循环/身份/数量/变化/完成码、空仓库与慢速分批响应下的整体超时，并断言无部分输出和命令白名单。
旧版 CI 在 Linux 和 macOS 上均配置了固定参考构建和诊断对照。
[当前离线流程](QUICKSTART.md#offline-review)使用已记录的 ipmitool 输出回放库存读取。
先按 [P1 说明](IPMITOOL_REFERENCE.md)构建 profile；其中区分 24 项差分映射与 62 次总执行。不代表真实 BMC 兼容认证或安全审计。

The direct `--cli` checker records **88 executions / 53 leaves per platform**: 33
complete stdout/stderr/exit matches, two acquisition differences, 11 failures
without partial output and seven safe local boundaries. It covers both FRU aliases
and access units, Extra fields, packed ASCII, timestamps, all threshold transitions and Physical
Security offsets, text/CSV, OEM layouts, allocation metadata, invalid arguments
and malformed responses. The two differences are short FRU progress and SEL
allocation completion failure. The earlier workflow paired this checker with the
original SDK comparison on both platforms.

直接 `--cli` 检查器每平台记录 **88 次执行、53 个叶项**：33 项完整 stdout/stderr/退出对照、
两项采集差异、11 项故障无部分输出及七项本地安全边界。覆盖 FRU 两个别名和访问单位、Extra、压缩 ASCII、时间、
全部阈值转换和 Physical Security 偏移、文本/CSV、OEM 布局、分配信息、非法参数及畸形响应。
两项差异为 FRU 短读进展和 SEL 分配完成码失败。旧版 CI 在两个平台上都配置了此检查器和原 SDK 对照。

The `--fru-fields` check compares complete CLI output and exit status for BCD Plus
and binary fields with byte-access `fru print 0` and word-access `fru list 0`.
The images cover all 16 BCD Plus symbols and empty and 63-byte binary fields.

定向 `--fru-fields` 检查对照字节访问的 `fru print 0` 和字访问的 `fru list 0`
的完整输出与退出码，覆盖全部 16 个 BCD Plus 字符、空二进制字段及 63 字节二进制字段。

The targeted `--sel-time` check compares four synthetic clock cases with the
fixed reference. It checks UTC, local time, relative time and the unspecified
value, plus one `0a/48` read and a graceful close in each session.

定向 `--sel-time` 检查与固定参考对照四个合成时钟场景，覆盖 UTC、当地时区、相对时间和未指定值，
并核对每次会话中的单次 `0a/48` 读取及会话正常关闭。

```sh
python3 tools/diagnostics_check.py --sel-time \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/sel-time-comparison.json
```

The field checker covers **31 direct projections across 41 executions**. Cases
include five- and six-byte capabilities, reserved bits, restart cause and
channel nibbles, unfamiliar SEL versions, unsigned limits and high-byte
record IDs. It compares all 16 standard or OEM record bytes and checks
the verbose generator, revision, sensor number, direction, event data and one
threshold description. Percentage, time and allocation are outside that field
checker and are covered separately by the direct CLI above. Full event
interpretation and hardware remain open.

字段检查器覆盖 **41 次执行、31 项直接映射**。用例包括五或六字节能力、保留位、重启原因及
通道半字节、未知 SEL 版本、无符号边界和高字节记录 ID。对照标准或 OEM 记录的全部 16 字节及
详细输出中的生成器、修订、传感器号、方向、事件数据和一项阈值描述。百分比、时间和分配信息不在该字段
检查器范围内，由上述直接 CLI 单独覆盖；完整事件解释及实机仍待验证。

The field checker requires the fixed fixture's record `0x1234` to report
`Upper Non-recoverable going high`; a missing description fails instead of skipping
the comparison. It also checks the exact set of 31 leaf IDs, including that
threshold leaf. Two small regression cases cover a missing description and a
missing leaf, without running a client or contacting any peer:

```sh
python3 -m unittest discover -s tools -p test_diagnostics_fields_check.py
```

字段检查器要求固定 fixture 的 `0x1234` 记录必须报告上述描述；缺失即失败，不会跳过对照。
还核对准确的 31 个叶 ID（包括阈值叶）。两个小型回归用例分别验证缺失描述和遗漏叶项会被捕获，
无需运行客户端或访问任何对端。

To bind a report to a commit, build and run the checker from a clean source
checkout. The report includes the commit, tree and archive SHA-256, the executed
binary SHA-256 and the working tree status.

在干净的源码检出中构建并运行检查器，报告会记录提交、树、归档 SHA-256、实际执行的二进制
SHA-256 及工作区状态。

References: IPMI v2.0 §§28 (chassis), 31 (SEL), 34 (FRU) and the IPMI FRU
Information Storage Definition; [ipmitool 1.8.19 source](https://github.com/ipmitool/ipmitool/tree/IPMITOOL_1_8_19/lib).
