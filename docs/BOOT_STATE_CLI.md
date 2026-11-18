# Boot state parameter CLI / 启动状态参数命令行

The read-only CLI now implements the complete normal fixed ipmitool 1.8.19
output for `chassis bootparam get <0..4> [set-selector]`. Together with the
[existing parameter-5 flow](BOOT_FLAGS_CLI.md) and later [parameter 6](BOOT_INITIATOR_CLI.md),
the later [mailbox hex CLI](BOOT_MAILBOX_CLI.md) extends the current range to 0..7
and explicit `bootmbox get block n`. Text and enumeration remain unavailable.
The earlier [mailbox block SDK](BOOT_MAILBOX.md) keeps separate API evidence.

只读 CLI 新增上述参数 0–4 的完整正常参考输出，后续参数 5/6 及[邮箱十六进制](BOOT_MAILBOX_CLI.md)
使当前范围扩至 0–7 和显式 `bootmbox get block n`，文本/枚举仍缺；下文保持原参数 0–4 批次身份。

## Layouts and output / 布局与输出

All layouts reuse the existing `BootParameter` response header/raw decoder.
This increment interprets parameter data inside the CLI and adds no public SDK
types or authentication behavior. Required lengths below exclude the two-byte
version/parameter header. Extra data and reserved bits remain in the lowercase
raw dump. Unknown versions and invalid/locked flags remain printable.

所有布局复用既有响应头/原始数据解码，在 CLI 中解释字段，不新增公共 SDK 类型或认证行为。
下表长度不含两个头字节；额外数据和保留位留在完整小写十六进制 raw 中，未知版本及锁定位仍打印。

| Parameter / 参数 | Required data / 必需数据 | Reference interpretation / 参考解释 |
| --- | --- | --- |
| 0 Set In Progress | 1 byte | Low two bits: set complete, set in progress, commit write, or reserved error / 低两位写事务状态 |
| 1 Service Partition Selector | 1 byte | Full unsigned byte, zero is unspecified / 完整无符号编号，零为未指定 |
| 2 Service Partition Scan | 1 byte | Bit 0 scan request, bit 1 discovered; no flags line when both clear / bit 0 扫描请求、bit 1 已发现，均清零时输出无标志 |
| 3 BMC boot flag valid bit clearing | 1 byte | Bits 4..0: PEF, timeout, watchdog, reset button, power button/wake / 从高至低五种不清除策略 |
| 4 Boot Info Acknowledge | 2 bytes | Second data byte bits 4..0: OEM, SMS, OS/service partition, loader, BIOS/POST; first data byte stays raw / 第二数据字节五种已处理标志，第一字节仅保留 raw |

The full header and all reference lines, bit order, spelling, indentation and
newlines are printed. Reserved high bits add no interpreted lines. The text
`commit write`, `Request BIOS to scan` and `has handled boot info` describes
stored data; printing it does not commit, initiate a scan or acknowledge anything.
Successful reads close the session and exit 0, including reserved state values.
CSV mode keeps the same text.

输出完整头部及所有参考行，保留位顺序、词句、缩进和换行。保留高位不增加解释行；上述可能像
动作的文本只报告已存状态，不提交、启动扫描或确认任何事件。正常读取（含保留状态值）关闭会话
后退出 0，CSV 保持相同文本。

## Selectors and read boundary / 选择器与读取边界

Command names remain case-sensitive. The existing numeric parser accepts the
tested decimal/octal/hex, signed and leading-ASCII-space forms. The parameter
is range-checked at 0..255 before its high bit is cleared. Only low-seven-bit
values 0..7 are currently accepted. The optional set selector is an unsigned byte,
defaults to zero, and is a read selector. Later words are ignored, including a
would-be block selector. Each accepted command sends exactly one `00/09` request
`[parameter, set-selector, 00]`. No `00/08`, write transaction, acknowledgement,
boot selection, power action or reset is sent. Unsupported commands/parameters
fail locally before connecting.

命令名区分大小写，数值沿用已测十进制/八进制/十六进制、符号及前导 ASCII 空白形式。参数先检查
0..255 再清除高位，当前仅接受低七位为 0..7；可选 set selector 为无符号字节，默认零，仅用于读取。
其后的词按参考忽略，不作为 block selector；每次只发送一次上述三字节 `00/09`，无写入或控制。
不支持的入口/参数在连接前拒绝。

The specification lists Get System Boot Options at **Operator** privilege. The
client retains User privilege without elevation or fallback. Mock successes do
not establish real-device permission acceptance; K02 stays open.

规范要求 **Operator**，客户端仍使用 User，不提权或回退；mock 成功不表示实机权限通过。

## Retained differences and remaining scope / 保留差异及剩余范围

The CLI requires the reported layout to match the requested parameter and checks
the required bytes before printing. The reference switches on the reported
layout instead. That mismatch/partial-output boundary is retained, including
the existing parameter-5 versus reported-4 case. Parameter 5 still requires five
flag bytes while the reference interprets four. Completion diagnostics and local
abort versus reference remote close remain different. Missing required fields
are local rejection tests, not claims of reference compatibility. Output/close
I/O behavior, ordinary RAKP lookup, wider options and CLI acceptance remain open.

本库在输出前检查响应编号与请求一致及必需长度，参考按响应编号解释；布局/部分输出差异继续
保留，包括原参数 5 收到参数 4 的情况。参数 5 五/四字节差异、完成码诊断、本地中止/远端关闭
差异不变；缺字段只作为本库拒绝边界，不称参考兼容。输出/关闭 I/O、普通 lookup 及更广 CLI 验收未决。

## Focused evidence / 针对性证据

```sh
moon test cmd/moonipmi --target native --deny-warn --frozen
python3 tools/chassis_cli_check.py --boot-state \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/boot-state-cli-comparison.json
```

The checker defines 108 executions across 63 leaves covering parameter 0..4
output, exits and read traces, four regressions, five retained differences and
eighteen local boundaries. It covers two-bit states, five-bit flags, unsigned
partition boundaries, reserved bits, acknowledgement byte selection, masked
selectors, extra data, CSV and trailing words. Tests use isolated loopback
mocks and synthetic credentials with explicit suite 17 and User+ for reference
comparisons.

检查器定义 108 次执行、63 个叶项，覆盖参数 0–4 的输出、退出码和请求轨迹、4 项回归、
5 项保留差异及 18 项本库边界。测试使用独立回环模拟及合成凭据，参考对照显式使用套件 17 和 User+。

The comparison exercises selected synthetic boot layouts. Operator permission
on hardware, completion and session-cleanup differences, and full CLI parity
remain open.

对照覆盖选定的合成启动布局。Operator 实机权限、完成码与会话清理差异及完整 CLI 兼容仍待验证。

Pinned reference: [parser, layouts and output](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c),
[numeric and hex helpers](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/helper.c).
