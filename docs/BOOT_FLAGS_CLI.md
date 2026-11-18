# Boot Flags CLI / 启动标志命令行

The unreleased CLI now implements the complete normal parameter-5 flow of fixed
ipmitool 1.8.19: `chassis bootparam get 5 [set-selector]`. It reuses
`Client.boot_parameter()` and `BootParameter.boot_flags()` without changing the
library's decoding or authentication policy. The later [parameter 0..4
increment](BOOT_STATE_CLI.md) and [parameter 6](BOOT_INITIATOR_CLI.md) extend the
current CLI range to 0..6, then [explicit mailbox hex output](BOOT_MAILBOX_CLI.md)
extends it to 0..7. Text/enumeration and wider boot output remain unavailable. The evidence below
describes the original parameter-5 batch.

未发布 CLI 新增固定 ipmitool 1.8.19 的上述参数 5 完整正常流程，复用已审底层读取/解码。
后续[参数 0–4](BOOT_STATE_CLI.md)、[参数 6](BOOT_INITIATOR_CLI.md)及[邮箱十六进制](BOOT_MAILBOX_CLI.md)
使当前 CLI 范围扩至 0–7，文本/枚举仍缺；下文证据保持原参数 5 批次身份。

## Syntax and read boundary / 语法与读取边界

Names are case-sensitive. The parameter and optional set selector use the
existing reference numeric syntax (decimal/octal/hex, optional sign and leading
ASCII whitespace), with range 0..255 checked before masking. Only parameters 5
and 133 (`0x85`, octal `0205`) map to the supported low-seven-bit parameter 5.
The set selector defaults to zero. These parameter-5 selectors remain supported
within the later 0..7 range. Later arguments are ignored as in the actual
reference parser; they do not select a block or run another command.

命令名区分大小写；参数与可选 set selector 使用既有参考数值语法，先检查 0..255 再取参数低
七位，参数 5 流程对应数值 5 或 133（当前总体 CLI 另支持 0–4/6–7）。set selector 默认零，其后
参数按参考忽略，既不选择 block，也不执行其他命令。

There is exactly one `00/09` request: `[05, set-selector, 00]`. There is no
`00/08`, acknowledgement, set-in-progress transaction, boot-device selection,
power control or reset. Parameters outside the current 0..7 range, `bootparam set` and `bootdev`
fail locally before connecting. The command's specification privilege is
**Operator**, while the client keeps User privilege without elevation. Mock
successes do not establish real-device permission acceptance; K02 remains open.

仅发送一次 `00/09`，请求为上述三个字节；无 `00/08`、确认、写事务、启动设备设置、电源控制
或复位。当前 0–7 以外参数和写入口在连接前拒绝。规范要求 **Operator**，客户端仍使用 User，不提权；
mock 成功不表示实机权限通过，K02 保持未决。

## Complete normal output / 完整正常输出

The command prints the full version byte, reported parameter and valid/locked
state, all raw parameter bytes in lowercase hex, then every reference Boot Flags
line. It retains reference order, case, wording and whitespace, including the
space before the newline on the BIOS boot-type line. All sixteen boot-device
values and reserved verbosity/console/mux values use the reference labels and
`Flag error` fallback. The fifth-byte device instance remains in the raw dump,
with no additional interpreted line, matching the reference. Invalid/locked
parameters and unknown version bytes are still printed. A normal result closes
the session and exits 0; CSV keeps the same text.

正常输出包括完整版本字节、响应编号/有效或锁定状态、全部小写十六进制原始数据及参考所有
Boot Flags 行，保留顺序、大小写、词句和空格（包括 BIOS 启动类型行末空格）。保留值按参考
输出 `Flag error`，第五字节 device instance 只在 raw 中显示，不新增解释行。锁定/未知版本仍
打印，关闭会话后退出 0；CSV 保持相同文本。

## Retained differences / 保留差异

The existing decoder requires reported parameter 5 and at least five flag data
bytes. It rejects four-byte flags before stdout, while the reference prints
them. If the BMC reports another parameter layout, the reference interprets that
layout, while this restricted CLI rejects it. Those length/layout and partial
output boundaries remain explicit. Completion `80`/`d4` diagnostics and local
abort versus reference remote close also differ. The CLI reports failures on
stderr and exits 1, retaining the established error policy. Shorter unchecked
reference reads are not executed. Output/close I/O failures, other global
options, ordinary RAKP lookup-bit behavior and wider boot CLI acceptance remain
open.

沿用要求参数 5、至少五字节的解码器；四字节数据或其他响应布局在 stdout 前拒绝，参考分别
继续打印标志或解释响应报告的其他参数，长度/布局/部分输出边界继续保留。完成码诊断与本地
中止/远端关闭也不同；本库失败输出 stderr、退出 1。更短的参考未检查读取不执行，输出/关闭
I/O、其他选项、普通 lookup 位及完整启动 CLI 验收仍未决。

## Focused evidence / 针对性证据

```sh
moon test cmd/moonipmi --target native --deny-warn --frozen
python3 tools/chassis_cli_check.py --boot-flags \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/boot-flags-cli-comparison.json
```

The separate mode has 76 executions / 46 leaves: 22 complete actual CLI
stdout/stderr/exit/read matches, four affected regressions (chassis status,
restart cause, nonzero MC self-test and automatic LAN statistics), four retained
differences and sixteen local boundaries. It covers selectors/numeric forms,
all boot-device values, verbosity/console/mux values, high/reserved bits, extra
data, CSV and ignored trailing control words. Every target request is restricted
to `05/set/00`; all peers are isolated loopback mocks with synthetic environment
credentials. Selected normal matches use suite17/User+ on both sides.

独立模式含 76 次执行、46 个叶项：22 项真实 CLI 全输出/退出/读取一致、4 项受影响回归、
4 项保留差异及 16 项本库边界。覆盖各数值/selector、全部启动设备及 verbosity/console/mux
值、保留位、额外数据、CSV 和忽略尾随控制词；只用合成环境凭据与独立回环模拟对端，正常
对照显式使用 suite17/User+。此前 65/36 库字段投影报告保持原身份，不升级为 CLI 证据。

The comparison exercises selected synthetic boot layouts. Operator permission
on hardware, completion and session-cleanup differences, and full CLI parity
remain open.

对照覆盖选定的合成启动布局。Operator 实机权限、完成码与会话清理差异及完整 CLI 兼容仍待验证。

Pinned reference: [Get Boot Parameter parser, output and dispatcher](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c),
[hex dump helper](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/helper.c).
