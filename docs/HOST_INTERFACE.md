# Saved host interface capabilities / 已保存的主机接口能力

`moonipmi host decode-capabilities <ssif|kcs|smic|bt> <file>` decodes one
existing local binary file. Supply only the bytes after a successful
completion code, not a full message, a device path or the completion code.
The layouts come from IPMI v2.0 rev. 1.1, Tables 22-12 and 22-13.

- SSIF: four bytes, including the leading reserved byte. The result names
  known transaction modes, separates the PEC declaration and shows both
  advertised message-size limits. Unknown flags and version codes stay raw.
- KCS and SMIC: three bytes, including the leading reserved byte. A reported
  `0xFF` input limit means at least 255 bytes, not exactly 255. The parser
  does not invent an output limit.
- BT: five bytes. Sizes are limits for the length fields, excluding the
  length bytes themselves. Response time and recommended retries are
  reported metadata; the CLI does not wait or retry an interface operation.

The command accepts no BMC options. It does not open a host driver, IO port,
SMBus device or network connection, and cannot test hardware support. Wrong
lengths or invalid zero fields fail before output. SDK:
`decode_host_interface_capabilities(kind, bytes)` or, for a response already
obtained by the caller, `Response::host_interface_capabilities(kind)`.

`moonipmi host decode-capabilities <ssif|kcs|smic|bt> <file>` 仅解码已存在的二进制文件，
内容是成功完成码之后的载荷，不是完整报文或设备路径。SSIF 分别显示模式、PEC 和输入输出大小；
KCS/SMIC 的 `0xFF` 表示至少 255 字节，不补造输出上限。BT 的长度字段和超时/重试值仅供查看。
不打开主机接口或网络、不改变设备、不宣称驱动可用。

## Saved host register readback / 已保存的主机寄存器读回

`host decode-interface-status <kcs|smic|bt> <file>` inspects one byte that
has already been saved. Specify the layout: KCS Status (IPMI Tables 9-1/2),
SMIC Flags (Table 10-1) or BT Control readback (Table 11-2). It separates
KCS phase and buffer flags from SMIC readiness/attention and BT busy/
attention fields. Unspecified and OEM bits stay raw. Nonzero BT readback
bits 0–1 are reported as unexpected, not as evidence that an operation
occurred. This is not a transfer trace, a driver or current status.
Nothing is opened except the supplied file. No register is touched,
no queue is read and no flow is started. SDK:
`decode_saved_host_interface_status(kind, bytes)`.

该入口只解码用户指定的一个历史字节，分别对应 KCS Status、SMIC Flags 或 BT Control 读回。
不混用状态位；保留厂商和未定义位。BT 低两位非零只报告异常读回，不推断动作；不打开寄存器、
驱动或设备，不启动通信。

## Saved ACPI SPMI table / 已保存的 ACPI SPMI 表

`moonipmi host decode-spmi <file>` examines the explicitly supplied 65-byte
revision-5 table (IPMI Appendix C3-1). It checks signature, declared length and
checksum; it is not a full ACPI compliance validator. The output distinguishes
advertised interrupt fields, retains unknown flags and shows the Generic
Address Structure and PCI-or-UID bytes without resolving them. The IPMI
revision stays in its recorded byte order. A boot-time table can be stale
after OS resource allocation. The CLI never reads firmware, evaluates ACPI
methods, opens a device or accesses a reported register. SDK: `decode_host_spmi(bytes)`.

`moonipmi host decode-spmi <file>` 只检查明确提供的 65 字节、修订 5 表的签名、声明长度及校验和，
不声称 ACPI 完整符合性。仅报告启动时声明的接口/中断，并保留 GAS 和 PCI/UID 原字节，不选路、不访问
固件或 ACPI 方法，也不打开设备或寄存器。操作系统分配后，表中资源可能不再有效。

## Saved SMBIOS Type 38 / 已保存的 SMBIOS Type 38

`moonipmi host decode-smbios-ipmi <file>` expects one Type 38 formatted
area, optionally followed by the empty double-NUL string section. It does
not read an SMBIOS table from a host or accept concatenated records.
[DSP0134 v3.9.0 §7.39](https://www.dmtf.org/sites/default/files/standards/documents/DSP0134_3.9.0.pdf)
defines the interface, revision, target/storage bytes and optional modifier
and interrupt fields. This view retains the raw base address and extensions,
does not reconstruct or use addresses, and does not interpret register or
interrupt settings for SSIF or unknown interfaces. SDK:
`decode_host_smbios_ipmi(bytes)`.

该命令只查看一条明确保存的 Type 38 格式区，可有空的双 NUL 字符串尾。区分省略的可选字段与
实际零字节，保留原始基址和扩展字节；不读固件，不重建或访问地址，也不将声明当成当前资源。

## Saved declaration comparison / 已保存声明的对照

`host compare-declarations <spmi-file> <smbios-type38-file>` validates
both supplied files and compares their declared interface and revision
fields independently (IPMI Appendix C3-1 and
[DSP0134 v3.9.0 §7.39](https://www.dmtf.org/sites/default/files/standards/documents/DSP0134_3.9.0.pdf)).
Same reserved bytes are not a known common interface. Revisions are
compared only at shared BCD precision with a nonzero single-digit major;
SPMI `01 50` and Type 38 `15` both describe 1.5, but extra
nonzero SPMI precision is not silently rounded. Raw declarations stay
visible; addresses and interrupts are not compared. Different interfaces
can both be valid, and equal fields do not identify a BMC or route.
SDK: `compare_saved_host_declarations(spmi, smbios)`.

此命令只分别对照明确提供的两份文件中的接口类型和可直接比较的 BCD 修订；保留或更细精度不强作一致，
不同接口也可能同时有效。保留原始字段，不比较地址/中断，不判定同一 BMC 或当前资源。

## Saved self-test report / 已保存的自检报告

`host decode-selftest <request-file> <reply-file>` accepts one saved
direct LUN-0 Get Self Test Results pair (IPMI §20.4). Provide logical
NetFn/LUN, command, and for the reply the completion and both result bytes.
Headers, completion and complete length are checked before any output.
A well-formed fatal or unimplemented result still decodes successfully:
the exit status reports parse success, not healthy hardware. Only the
defined corruption result interprets the detail byte as flags. Nothing
runs a test, opens an interface, or confirms the device's current health.
SDK: `decode_saved_self_test(request, reply)`.

只接受保存的直连 LUN 0 Get Self Test Results 请求和完整响应。错误完成码不当作自检结果；
合法的严重故障或不实现仍会成功解码，退出码不代表健康。只在标准损坏类型解读详情位，
不运行自检或访问设备。

<a id="saved-multipart-ssif-repository-read--已保存的-ssif-多段仓库读取"></a>

## Saved SSIF repository read / 已保存的 SSIF 仓库读取

`host decode-ssif-sdr <request-file> <read-blocks-file>` inspects one
saved LUN-0 whole Get SDR exchange (IPMI §§12.2, 12.4–5, 33.12). Each file
contains SMBus command, count and data only, without bus addresses, PEC
or transaction markers. A multipart reply file concatenates one start, zero or
more numbered middle blocks, and one end from the same attempt. It
does not interpret captures with retries or alternative markers.
The parser follows the detailed IPMI Tables 12-6/7/9 and the
[Linux v6.12 SSIF receiver](https://github.com/torvalds/linux/blob/v6.12/drivers/char/ipmi/ipmi_ssif.c#L600-L679)
for markers and full middle-block size, not the conflicting marker
summary in IPMI Table 12-10. A single-part reply uses command byte `03h` and its exact data count (up to
32 bytes, Table 12-5). A multipart logical reply holds 33–255 bytes. Both
forms require a successful completion, the next record ID and one complete
matching SDR before producing output. For example, an 18-byte FRU locator
fits in a 23-byte single-part reply. A command failure reports its completion
code on stderr and leaves stdout empty. Nothing is sent and a match does not verify the source.
SDK: `decode_saved_ssif_sdr_record(request, read_blocks)`.

只拼接同一次已保存的 SSIF 整条仓库读取。文件只包含命令、字节计数和数据，不含总线地址/PEC，
也不解释跨重试的资料。单段回复的计数须与实际数据长度相符，最多 32 字节；多段逻辑回复为 33–255 字节。
两种格式都只解码一条与请求匹配的完整 SDR。读取失败时在 stderr 报告完成码，stdout 为空。使用标准详细表和 Linux 固定版本一致的标记；不发送操作、不证明来源。

## Saved host Device ID frames / 已保存的主机设备标识帧

`moonipmi host decode-device-id <kcs|smic|bt|ssif> <request-file> <reply-file>`
accepts two explicitly saved message byte strings, not bus/register traces.
It supports only a direct LUN-0 Get Device ID pair. KCS and SMIC use the
NetFn/LUN and command fields, while BT must also carry exact length bytes
and the same full sequence byte (IPMI §§9.2–3, 10.14–15, 11.1–3; §20.1).
For SSIF, provide each single-part block as the SMBus command byte,
count byte and IPMI message (IPMI §§12.2/12.4). Do not include bus
addresses, protocol markers or PEC. The decoder checks the single-part
commands and block counts; it does not assemble multipart blocks or
validate a PEC. Only a successful completion and a valid Device ID
payload produce output. Other commands and incomplete or unmatched
frames are not interpreted. Matching fields are not proof of origin, execution or
hardware support. SDK: `decode_host_device_id_exchange(kind, request, reply)`.

`host decode-device-id` 只接受分别保存的 KCS/SMIC/BT/SSIF 本地 LUN 0 Get Device ID 请求和回复。
BT 校验长度和完整序号；单段 SSIF 文件由 SMBus 命令、字节计数和 IPMI 消息组成，不包含地址、
传输标记或 PEC，不拼接多段。匹配且成功的响应才显示设备声明及原始数据。不开主机驱动，不发送命令，
不验证实际设备或帧来源。

## Saved message flags / 已保存的消息标志

`moonipmi host decode-message-flags <file>` reads one byte from a successful
Get Message Flags payload (Table 22-5), excluding the completion code. It
reports receive availability, event-buffer full and watchdog pre-timeout
indications from that byte. A clear flag is not current evidence about queue
contents. Reserved and OEM bits stay opaque in the raw value. No queue is
read, consumed, cleared or modified. SDK: `decode_host_message_flags(bytes)`
or `Response::host_message_flags()` for an already obtained response.

`moonipmi host decode-message-flags <file>` 仅解码已保存的一字节标志，分别显示消息可用、事件缓冲满和
看门狗预超时；保留厂商和保留位，不把历史状态当成当前队列内容，不读取、消费或清除队列。

## Saved event buffer record / 已保存的事件缓冲记录

`moonipmi host decode-event-buffer <file>` decodes one previously saved
16-byte successful payload in SEL record format (Table 22-11). A raw ID of
`0xFFFF` can be a dummy when logging was unavailable; `0x0000` is reserved
too. Neither becomes an SEL entry ID. A nonreserved ID is only the reported
value, not a check of any repository or proof of identity. The command does
not retrieve an event from a controller or clear the buffer. SDK:
`decode_host_buffered_event(bytes)` or `Response::host_buffered_event()`.
The latter distinguishes the specified empty completion from other failures.

`moonipmi host decode-event-buffer <file>` 只解码一条已保存的 16 字节事件缓冲记录。
FFFFh 占位和 0000h 保留值都不当成已保存 SEL 的记录号；其他值也只是报告，不查询仓库、
不确认事件归属，不读取或清除设备缓冲。

Synthetic native CLI check / 合成原生命令检查：

```sh
moon build cmd/moonipmi --target native --frozen
python3 tools/host_capabilities_file_check.py _build/native/debug/build/cmd/moonipmi/moonipmi.exe
```
