# Stored restart cause CLI / 已存重启原因命令行

The unreleased CLI adds the fixed ipmitool 1.8.19 `chassis restart_cause`
command through the existing `Client.restart_cause()` API. It sends exactly one
empty-payload Get System Restart Cause (`00/07`). Reading the stored cause does
not restart the controller or chassis. [Boot-parameter raw reads and Boot Flags
decoding](BOOT_OPTIONS.md) are available; other boot interpretation/CLI, POH
precision and `mc info` names remain open. `lan print` is implemented with safe
short-data errors.

未发布 CLI 通过既有 API 新增 `chassis restart_cause`，只发送一次无参数 `00/07`，读取已存
重启原因，不触发控制器或机箱重启。启动参数原始读取/Boot Flags 解码已具备；其他启动参数
解释/CLI、POH 精度及 `mc info` 名称数据继续未决；`lan print` 已实现，短数据采用安全错误。

## Complete normal flow / 完整正常流程

The command prints exactly `System restart cause: `, the reference description,
and a newline, then closes the session and exits 0. It uses the existing API's
low-nibble decoding and twelve known descriptions (`0` through `11`). Reserved
causes `12` through `15` use the reference fallback `Unknown (0x0C)` through
`Unknown (0x0F)`, including uppercase hex digits. The response's channel byte and
reserved bits do not add output. The API's numeric cause/channel and optional
description behavior are unchanged.

命令按上述前缀、参考描述及换行输出，关闭会话后退出 0。复用 API 的低四位解析及十二个已知
描述；12..15 按参考输出大写十六进制的 `Unknown (0x0C)` 至 `Unknown (0x0F)`。响应通道字节和
保留位不增加文本，API 的数值原因/通道及可选描述行为不变。

Names are case-sensitive. CSV retains the same text, and trailing arguments are
ignored as in the reference dispatcher; words such as `power reset` never trigger
another command. No `mc` or root-level alias is added. Power actions are separate commands.
Policy changes and boot writes remain unsupported. Authentication, privilege and
sensitive-field policies are unchanged.

命令名区分大小写，CSV 保持相同文本；按参考忽略尾随参数，`power reset` 等词不会触发另一条
命令。不新增 `mc` 或顶层别名，电源操作使用独立命令，仍不支持策略设置及启动写入。认证、权限和敏感字段
策略不变。

## Retained boundaries / 保留边界

The existing decoder requires exactly two response bytes. The reference reads
only byte zero, accepting one-byte prefixes and ignoring extra bytes. Those two
length differences are retained, together with completion-error diagnostics and
local abort versus reference remote close. Failure produces no status stdout and
exits 1. Empty successful responses are checked only locally without relying on
unchecked reference data. Post-output close failures, wider global options and
real-device behavior are not fully accepted.

既有解码器严格要求两个响应字节；参考仅读第零字节，接受单字节前缀并忽略额外字节。两类长度
差异及完成码诊断、本地中止/参考远端关闭差异继续保留。失败不输出状态，退出 1；空成功响应
只测本库边界，不依赖参考未检查数据。输出后关闭失败、其他全局选项和实机行为尚未完整验收。

## Focused evidence / 针对性证据

```sh
moon test cmd/moonipmi --target native --deny-warn --frozen
python3 tools/chassis_cli_check.py --restart-cause \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/restart-cli-comparison.json
```

This separate checker mode has 61 executions / 33 leaves: 20 complete restart
text/exit/request matches, four affected regressions (chassis status, policy list,
nonzero MC self-test, automatic LAN statistics), four retained differences and six
local boundaries. It covers all sixteen cause values, masked high bits, channel
variations, CSV/trailing arguments, unsupported/denied completions, one/three-byte
responses, empty payloads and rejected aliases/controls. Every `00/07` has an empty
request; the policy regression is restricted to `00/06 03` NO_CHANGE. All tests use
synthetic environment credentials and isolated loopback peers.

独立模式含上述 61 次执行、33 个叶项，覆盖全部十六种原因和正常文本/退出/请求；仅用合成凭据及
独立回环模拟对端，不扫描或连接实机。策略回归仅用 NO_CHANGE；其规范 Operator 要求和当前
User mock 证据边界见[恢复策略说明](POWER_RESTORE_POLICIES.md)，不表示实机权限通过。

The checker covers selected read-only commands against a synthetic peer. Full
chassis-family acceptance and hardware permissions remain open.

检查器使用合成模拟对端验证选定的只读命令。完整机箱功能族和实机权限仍待验收。

Pinned reference: [command and dispatcher](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c),
[known descriptions](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_strings.c),
[unknown-value formatting](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/helper.c).
