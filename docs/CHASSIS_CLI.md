# Chassis status and power-control CLI / 机箱状态与电源控制命令行

The unreleased CLI now implements `chassis status`, `chassis power status` and
the `power status` shortcut. Each sends one empty-payload Get Chassis Status
(`00/01`) through the existing `Client.read(GetChassisStatus)` and
`Response.chassis_status()` API. Connection options follow the [restricted CLI](CLI.md).

上述三条实时命令各通过既有 API 发送一次无参数 `00/01`。连接选项沿用[受限 CLI](CLI.md)。

## Inspect a saved chassis power report

Run either example from the SDK root.

```sh
moonipmi chassis decode-status examples/chassis_status/on-after-loss.rsp
moonipmi chassis decode-status examples/chassis_status/off-after-fault.rsp
```

The first synthetic reply reports power on when captured, a prior AC failure,
and a policy of restoring the previous state when AC returns. The second
reports power off, a previous shutdown due to a power fault, and an always-on
policy. The policy describes what is configured for AC restoration.

Supply one saved direct LUN-0 logical reply beginning with `04 01`, followed
by its completion code and command data. Both standard successful reply lengths
give the same three-field view. The event list names AC failure, overload
shutdown and power fault shutdown. Other defined last-event flags appear once
as `other reported event`. With no defined flags set, it reads `none reported`.
A reported policy of `unknown` stays unknown. A failed reply yields its
completion code and no summary.

For the same fields in an application, call `decode_saved_chassis_power_status(reply)`.
The `restore_policy` codes 0 through 3 mean always-off, previous, always-on and
unknown respectively. [IPMI Table 28-3](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=416) · [ipmitool 1.8.19](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c#L390-L417)

Add `full` to use the `chassis status` field layout for the same saved reply.

```sh
moonipmi chassis decode-status examples/chassis_status/off-after-fault.rsp full
```

The full report includes the stored power and control faults, intrusion,
lockout, drive and cooling/fan status, and optional front-panel button
permissions and states. If the fourth data byte is absent, the report has no
front-panel rows. A reported zero byte displays `Front Panel Control  : none`.
The `Saved Get Chassis Status` heading identifies the report as a capture.
The SDK entry `decode_saved_chassis_status(reply)` returns the validated
`ChassisStatus`. Reproduce the fixed reference comparison with
`python3 tools/saved_chassis_status_check.py <native-cli> --reference-profile <profile.json>`.

在保存的回包后加 `full`，可查看采集时报告的电源及控制故障、机箱入侵、面板锁定、盘和风扇状态。
第四个数据字节缺省时省略按钮行，明确返回零时显示 `none`。SDK
`decode_saved_chassis_status(reply)` 返回同一份已校验的完整状态。

## Read a saved restart cause or power-on counter

Each command takes one saved direct LUN-0 logical reply. Run these examples
independently from the SDK root.

```sh
moonipmi chassis decode-restart-cause examples/chassis_status/restart-cause.rsp
moonipmi chassis decode-poh examples/chassis_status/poh.rsp
```

The restart reply begins with `04 07` and its completion code. The example
reports `watchdog expired` with cause code `0x04`. Code `0x00` reports an
unknown cause, `0x05` reports OEM, and `0x0c` through `0x0f` retain their
numeric code with the description `reserved`. This is the device's last
reported restart cause. Connecting it to a particular incident requires
separate evidence.

The POH reply begins with `04 0f` and its completion code. The example
reports 258 counts at 15 minutes per count, giving 3870 accumulated
power-on minutes. The product uses unsigned 64-bit arithmetic and preserves
a reported zero count or zero unit. A zero unit leaves the
raw count visible. This cumulative reading across power cycles cannot establish
how long the current boot has been running.

The SDK exposes `decode_saved_restart_cause(reply)` and
`decode_saved_poh_counter(reply)`. Use `PowerOnHours::total_minutes()` for the
exact count × unit calculation. [IPMI §28.11](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=421) · [§28.14](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=428)

## Compare two saved power-on counters

Supply two POH replies in acquisition order. Include `--same-device-in-order`
only when you can identify both the common device and the order of the reads.

```sh
moonipmi chassis compare-poh --same-device-in-order \
  examples/chassis_status/poh.rsp examples/chassis_status/poh-later.rsp
```

The packaged samples report 258 and 262 counts at 15 minutes per count. The
comparison shows a difference of 4 counts and 60 counted minutes. Equal readings
at the same nonzero granularity yield zero differences. An undeclared device
or order, a zero unit, differing units or a lower second count leaves both
readings visible with a reason and no difference fields. All of these outcomes
exit successfully for a pair of decoded reports.

The counted difference alone cannot establish elapsed wall time, current uptime,
a counter reset or a wrap. The SDK entry `compare_saved_poh_counters(first_reply,
second_reply, same_device_in_order=true)` returns both readings and a typed outcome.

## Normal reference output / 正常参考输出

`chassis status` prints every field of the fixed reference's normal response:

- System power, overload, interlock, main/control faults and all four restore
  policies, including `unknown`.
- Last power events in bit order: `ac-failed `, `overload `, `interlock `,
  `fault `, `command`. The first four retain their trailing spaces; reserved bits
  do not add text.
- Intrusion, front-panel lockout, drive and cooling/fan status.
- No front-panel lines for a three-byte response; `Front Panel Control  : none`
  for a zero fourth byte; otherwise all four permission and four disabled-state
  lines in Sleep/Diag/Reset/Power order, with the reference labels and spacing.

`chassis status` 完整输出参考的电源及故障、全部恢复策略、按位排列且保留尾随空格的最后电源事件、
入侵/锁定/驱动器/风扇状态及可选面板状态。三字节响应不输出面板行；第四字节为零输出 `none`，
非零则按参考顺序输出全部八行。保留位不被解释为额外状态。

Both power-status forms print exactly `Chassis Power is on\n` or
`Chassis Power is off\n` from the same read. They do not change a restore
policy. All three command names are case-sensitive; reference dispatchers ignore
trailing arguments, including CSV-mode calls. Ignored words never dispatch another
operation. A complete valid response prints status, closes the session and exits 0.

两个电源状态入口通过同一读取精确输出上述单行文本，不改变恢复策略。三种命令名均区分
大小写，分发器按参考忽略尾随参数，CSV 模式保持文本；被忽略的词不会触发另一操作。完整合法
响应输出状态、关闭会话并退出 0。

Power on/off/up/down/cycle/reset/diag/soft/acpi, identify, boot configuration and
all other controls remain unsupported. Reading the status and showing button
permissions does not press a button, clear events or change the device.

电源开关/循环/复位/诊断/软关机、identify、启动配置等控制仍不支持。读取状态和显示按钮权限
不会按下按钮、清空事件或修改设备。

## Retained differences / 保留差异

The existing decoder accepts exactly three or four bytes, also for power status.
The reference full-status code ignores bytes beyond the fourth; its power-status
code reads only byte zero, so one/two-byte prefixes and extra bytes print a state.
These are recorded differences, not compatibility passes. No policy was changed
to hide them. Zero-byte power responses and short full-status layouts are tested
only locally, without relying on unchecked reference tail reads.

既有解码器严格接受三/四字节，也用于电源状态。参考完整状态忽略第四字节后的数据，电源状态
仅读第零字节，一/两字节前缀及多余字节仍输出状态；这些明确记录为差异，不计通过。本批不改动
策略来掩盖差异。零字节电源响应及短完整状态仅作本库边界，不依赖参考未检查尾部值。

Acquisition/completion failures produce no status stdout and exit 1. Diagnostic
text and local abort versus the reference's remote close remain different;
post-output close failures, other global-option edges and device-dependent behavior
are not fully accepted. Existing statistics/alert/MC differences and `mc info`
name-data gaps remain open; `lan print` is implemented with safe short-data errors.

采集/完成码失败不输出状态，退出 1；诊断文本及本地中止/参考远端关闭继续有差异。输出后关闭
失败、其他全局选项边界和设备相关行为尚未完整验收。旧统计/告警/MC 差异及 `mc info` 名称数据层
仍未解决；`lan print` 已实现，短数据采用安全错误。

## Power control / 电源控制

The CLI also supports `chassis power on|up|off|down|cycle|reset|diag|soft|acpi`
and `power` shortcuts through one `00/02` request. The typed
`PowerControlAction` API exposes the same values. Output, completion errors and
late/close-response behavior match the fixed reference, including retaining Close
Session diagnostics without changing the command exit code. A late command
response is uncertain and is never retried. Evidence is synthetic only.

CLI 还支持 `chassis power on|up|off|down|cycle|reset|diag|soft|acpi` 及 `power` 快捷入口，
每次仅发送一个 `00/02` 请求；类型化 `PowerControlAction` 暴露相同值。输出、完成码及迟到/
关闭响应行为与固定参考一致，保留 Close Session 诊断但不改变命令退出码。
命令响应迟到属于结果不确定，绝不重试。证据仅来自合成环境。

`tools/power_control_cli_check.py` covers 64 executions / 32 leaves per platform,
including actual power-state transitions and close failures.

`tools/power_control_cli_check.py` 每平台覆盖 64 次执行、32 个叶项，包括实际合成电源状态变化和关闭失败。

## POH and identify / 通电计数与识别

`chassis poh` uses the reference's single-precision `float` computation for
`POH Counter` output; the SDK retains exact `UInt64` minutes. `chassis identify`
supports zero data (default 15 seconds), one-byte interval and two-byte force.
Interval text uses reference numeric parsing, while `chassis identify help`
keeps the reference's extended help and exit 1. Force completion failures include
the reference warning and trailing blank line. `tools/chassis_aux_cli_check.py`
covers **66 executions / 34 leaves per platform**, including max-value rounding,
request lengths, interval forms, completion errors and late/close responses.

`chassis poh` 使用参考单精度 `float` 计算 `POH Counter` 文本，SDK 仍保留精确 `UInt64` 分钟。
`chassis identify` 支持零数据默认 15 秒、单字节 interval 和双字节 force。interval 使用参考数字语法；
`chassis identify help` 保留扩展帮助和退出 1，force 失败包含参考警告及尾随空行。
`tools/chassis_aux_cli_check.py` 每平台执行 66 次、形成 34 个叶项，覆盖最大值舍入、请求长度、
interval 形式、完成码及迟到/关闭响应。

## Focused evidence / 针对性证据

```sh
moon test cmd/moonipmi --target native --deny-warn --frozen
python3 tools/chassis_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/chassis-cli-comparison.json
```

The checker uses real CLI binaries and synthetic environment credentials against
separately reset loopback peers. Its 72 executions / 39 leaves include 24 complete
chassis/power text/exit/request matches, three affected regressions (nonzero MC
self-test result, automatic LAN statistics, explicit LAN alert), six retained
length/completion/cleanup differences, and ten local boundaries (four short layouts
and six rejected controls/case variants). All eight front-panel bits, four restore
policies, power/fault/event/misc masks, absent/zero/nonzero optional bytes, both
power aliases, CSV and trailing arguments are covered. A trace allowlist excludes
controls and clearing; no real device or credentials are used.

检查器对真实 CLI 使用合成凭据和独立重置的回环模拟对端，记录完整输出/退出码/请求响应。上述
有限用例覆盖完整正常字段和三个既有路径回归，并保留错误差异；白名单拒绝控制和清零，不涉及
实机或真实凭据。测试数量不代表完整功能族验收。

The checker covers selected read-only commands against a synthetic peer. Full
chassis-family acceptance and hardware permissions remain open.

检查器使用合成模拟对端验证选定的只读命令。完整机箱功能族和实机权限仍待验收。

Pinned [chassis status, power-status functions and dispatchers](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c).
