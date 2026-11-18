# Boot Initiator Info CLI / 启动发起者信息命令行

The read-only CLI now implements the complete normal parameter-6 flow from fixed
ipmitool 1.8.19: `chassis bootparam get 6 [set-selector]`. It reuses the existing
`Client.boot_parameter()` read and response header/raw decoder. Together with
parameters 0..5, that increment's supported CLI range was 0..6; the later
[mailbox hex CLI](BOOT_MAILBOX_CLI.md) extends the current range to 0..7. The public SDK still
exposes parameter 6 as raw `BootParameter` data; this increment adds its CLI
interpretation, with no new public type or authentication behavior.

只读 CLI 新增固定参考参数 6 的完整正常流程，该增量范围为 0–6，后续[邮箱 CLI](BOOT_MAILBOX_CLI.md)
使当前范围扩至 0–7。公共 SDK 对参数 6 仍返回原始数据；本批不新增公共类型或认证行为。

## Fields and one read / 字段与单次读取

Parameter 6 requires nine data bytes after the two-byte response header:

| Data / 数据 | Interpretation / 解释 |
| --- | --- |
| Byte 0 | Low four bits are the channel number / 低四位通道编号 |
| Bytes 1..4 | Little-endian unsigned session ID, eight uppercase hex digits plus `h` / 小端无符号会话号，八位大写十六进制加 `h` |
| Bytes 5..8 | Little-endian unsigned timestamp / 小端无符号时间戳 |

The command prints the full response version, reported parameter and locked bit,
all raw data, then the reference Boot Initiator Info/channel/session/time lines.
Reserved channel bits and extra data stay in the raw dump. The reported session
identifier is data returned by parameter 6; authentication secrets are not added
to the output. Successful results close the session and exit 0, including unknown
versions, locked responses and unspecified timestamps. CSV retains the same text.

输出完整版本、响应编号/锁定位、全部 raw 及参考信息行；保留通道高位和额外数据。会话号为参数 6
返回的字段，输出不添加认证秘密。未知版本、锁定及未指定时间等正常结果仍关闭会话后退出 0。

Names remain case-sensitive. Parameter bytes 6 and 134 (`0x86`, octal `0206`)
select parameter 6 after the existing 0..255 range check and high-bit mask.
The optional set selector defaults to zero and retains its eight bits. It is a
read selector. Later arguments are ignored as the reference does; a supplied
third numeric argument does not become a block selector. Exactly one `00/09`
request `[06, set-selector, 00]` is sent. No `00/08`, acknowledgement, boot
selection, mailbox write, power control or reset is performed.

命令名区分大小写，参数先检查 0..255 再清高位，6/134 均读取参数 6。set selector 默认零并保留
八位，仅为读取选择器；后续词按参考忽略，不成为 block selector。仅一次上述 `00/09`，无写入或控制。

Get System Boot Options remains an **Operator** command in the specification.
The client retains User privilege, with no elevation or fallback. Loopback mock
success does not establish real-BMC permission acceptance; K02 remains open.

规范权限仍为 **Operator**，客户端保持 User，不提权或回退；mock 不能证明实机权限通过。

## Reference time behavior / 参考时间行为

The CLI uses a small private native formatter with libc `gmtime_r`, `localtime_r`
and `strftime`, applying the process's time locale. It keeps the formatted bytes
without assuming UTF-8 and does not change system locale/timezone settings.
The fixed reference's numeric-time rules are retained:

- `ffffffff` is `Unspecified`; zero is valid and displays `S+ 00:00:00`.
- Values below `20000000` use GMT calendar fields and `S+ %H:%M:%S` for the first
  day or `S+ %y/%j %H:%M:%S` thereafter. The year/day fields follow the reference's
  calendar formatting, rather than a newly defined elapsed-years interpretation.
- At exactly `20000000`, numeric date/time formatting already applies while the
  reference still obtains GMT calendar fields, even with a non-GMT local zone.
- Higher values except `ffffffff` use local time with `%x %X %Z`; this includes
  unsigned values beyond the signed 32-bit timestamp boundary.

时间格式使用私有 libc 适配，保留格式化字节及进程时间 locale，不改系统设置。`ffffffff` 才为
未指定，零为有效相对时间；低于 `20000000` 按参考 GMT 相对格式，达到该值时已用普通日期格式
但仍取 GMT 日历，高于该值再用本地时间。保留参考年/年内日格式及无符号高位时间行为。

The finite direct comparisons pin `LC_ALL=C` and record each `TZ`, including
UTC, fixed positive/negative offsets and explicit daylight-saving rules.
Other installed locales and `-Z`/wider global-option behavior are not newly
certified by this batch. Formatting failure follows the existing fail-before-
stdout error policy; output/close I/O parity remains unresolved.

直接对照固定 C locale，并逐次记录 UTC、正负偏移及明确夏令时规则。其他 locale 及 `-Z` 等更广
选项未因此取得验收；格式化失败沿用输出前失败策略，输出/关闭 I/O 差异仍保留。

## Remaining scope / 剩余范围

The decoder requires reported parameter 6 and all nine bytes before printing.
The reference dispatches on the reported layout and performs unchecked reads
of required fields. Layout/short-response differences, completion diagnostics
and local abort versus reference remote close remain explicit. Existing
parameter-5 five/four-byte and reported-layout differences are unchanged.

本库要求响应编号为 6 且数据至少九字节后才打印；参考按响应布局解释且不检查字段长度。
短响应/布局、诊断/本地中止与远端关闭、旧参数 5 五/四字节差异继续保留。

[Mailbox block reads](BOOT_MAILBOX.md) and the [explicit mailbox hex CLI](BOOT_MAILBOX_CLI.md)
cover parameter 7. [IANA registry lookup](IANA_NAMES.md) supports configured
files. Complete registry supply, mailbox text, enumeration and boot controls
remain open.

[邮箱块 SDK](BOOT_MAILBOX.md)和[显式邮箱十六进制 CLI](BOOT_MAILBOX_CLI.md)支持参数 7。
[IANA 注册表查找](IANA_NAMES.md)支持配置的文件。完整表供应、邮箱文本、枚举和启动控制仍待完成。

## Focused evidence / 针对性证据

```sh
LC_ALL=C TZ=UTC moon test cmd/moonipmi --target native --deny-warn --frozen
python3 tools/chassis_cli_check.py --boot-initiator \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/boot-initiator-cli-comparison.json
```

The separate mode has 82 executions / 51 leaves: 22 complete parameter-6 actual
CLI byte-output/exit/read matches, four affected regressions (parameters 0, 4,
5 and automatic LAN statistics), five retained differences and twenty local
boundaries. It covers timestamp/day/epoch/unsigned boundaries, calendar and
timezone behavior, session/channel bits, selectors, raw/extra bytes, CSV and
ignored control words. All peers are isolated loopback mocks with synthetic
credentials and suite17/User+ for selected normal pairs.

独立模式含 82 次执行、51 个叶项：22 项新参数完整 CLI 一致、4 项受影响回归、5 项保留差异和
20 项本库边界，覆盖上述字段/时间/时区及选择器，仅独立回环模拟和合成凭据。

The comparison exercises selected synthetic boot layouts. Operator permission
on hardware, completion and session-cleanup differences, and full CLI parity
remain open.

对照覆盖选定的合成启动布局。Operator 实机权限、完成码与会话清理差异及完整 CLI 兼容仍待验证。

Pinned reference: [parameter-6 fields/parser](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c),
[numeric time formatter](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_time.c),
[timestamp constants](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/include/ipmitool/ipmi_time.h).
