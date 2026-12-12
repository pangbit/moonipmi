# Supported power-restore policies / 支持的电源恢复策略

The unreleased API and CLI implement the fixed ipmitool 1.8.19
`chassis policy list` flow. This lists supported policies; the current policy is
already available through chassis status. [Boot-parameter raw reads and Boot Flags
decoding](BOOT_OPTIONS.md) are available; other boot interpretation/CLI and POH
display precision remain open.

未发布 API 和 CLI 实现固定 ipmitool 1.8.19 的 `chassis policy list` 完整正常流程，查询支持的
策略。当前策略已可通过机箱状态读取；[启动参数原始读取/Boot Flags 解码](BOOT_OPTIONS.md)已具备，
其他启动参数解释/CLI 和 POH 显示精度继续未决。

## Query and API / 查询与接口

The reference uses **Set Power Restore Policy (`00/06`) with NO_CHANGE (`03`)**
for this read. `Client.power_restore_policies()` sends exactly that fixed payload
once, with no policy argument or setter. It cannot select always-off, previous or
always-on. Session authentication and privilege policy are unchanged.

参考通过 **Set Power Restore Policy（`00/06`）的 NO_CHANGE（`03`）** 选项进行查询。
`Client.power_restore_policies()` 只发送一次固定参数，没有策略入参或设置入口，不能选择
always-off、previous 或 always-on。认证和权限策略不变。

The specification's command privilege table assigns `00/06` to **Operator**,
including this NO_CHANGE query. The client keeps its existing User session and
can receive an insufficient-privilege completion; it does not elevate privileges.
Successful User-level mock exchanges are not real-device permission acceptance.

规范命令权限表将 `00/06`（包括 NO_CHANGE 查询）列为 **Operator**。客户端仍使用既有 User
会话，可能收到权限不足完成码，不自动提权。User 级 mock 成功不表示实机权限验收通过。

`Response.power_restore_policies()` requires a successful completion and at least
one support byte. `PowerRestorePolicies` exposes `always_off` (bit 0), `previous`
(bit 1), `always_on` (bit 2), and the complete `raw` payload. Reserved bits and
additional bytes are preserved, while the reference text uses only those three
bits. Empty successful responses fail without assuming unchecked reference data.

解析器要求成功完成码和至少一个支持字节。结果提供 bit 0/1/2 对应的三个布尔值及完整 `raw`，
保留保留位和额外字节；参考输出仅使用这三位。成功但缺失必需字节时拒绝，不依赖参考未检查数据。

```moonbit
let policies = client.power_restore_policies()
let supports_previous = policies.previous
```

## CLI behavior / 命令行行为

The case-sensitive `chassis policy list` prints the prefix
`Supported chassis power policy:  `, then `always-off `, `always-on ` and
`previous` in that order when supported, followed by a newline. The two spaces
after the colon and the first two labels' trailing spaces are retained, including
an empty bitmap. CSV still prints this text. As in the reference dispatcher,
trailing words are ignored and never dispatch a change. Success closes the session
and exits 0. Policy changes and boot writes are rejected before connecting.
Power controls are separate state-changing commands.

命令区分大小写，按上述顺序及支持位输出，保留冒号后两个空格、前两个标签的尾随空格和换行；
空位图也输出前缀。CSV 保持文本。按参考忽略尾随词，不触发策略变更。成功后关闭会话并退出 0；
策略设置和启动写入在连接前拒绝。电源控制是单独的命令，会改变设备状态。

Completion failures produce no status stdout and exit 1. Existing diagnostic
text and local abort versus reference remote close remain different, as do the
previous CLI/packet/default/permission decisions. Post-output close failures and
real-device privileges are not accepted by these fixtures. C04/C05/C06/C08/C09
stay P/D; `mc info` name data remains open. `lan print` is implemented with safe
short-data errors.

失败完成码不输出状态，退出 1；诊断文本和本地中止/参考远端关闭仍有差异，旧 CLI/报文/默认值/
权限裁决保持。模拟证据不验收输出后关闭失败或实机权限，各功能族仍为 P/D；`mc info` 名称数据层
仍未解决，`lan print` 已实现并保留短数据安全错误。

## Focused evidence / 针对性证据

```sh
moon test power_policy_test.mbt chassis.mbt cmd/moonipmi --target native --deny-warn --frozen
python3 tools/chassis_cli_check.py --policy-list \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/power-policy-comparison.json
```

The policy-list mode defines 43 executions across 25 leaves. It covers all eight
support combinations, reserved bits, extra bytes, CSV and trailing words, empty
responses and rejected changes. The synthetic peer and request trace assert
the fixed `03` payload for every `00/06` query. The default checker mode covers
chassis status.

策略查询模式定义 43 次执行、25 个叶项，覆盖八种支持组合、保留位、额外字节、CSV 与尾随参数、
空响应及被拒绝的变更。模拟对端与请求轨迹均断言每个 `00/06` 请求携带固定载荷 `03`。默认模式检查机箱状态。

The checker covers selected read-only commands against a synthetic peer. Full
chassis-family acceptance and hardware permissions remain open.

检查器使用合成模拟对端验证选定的只读命令。完整机箱功能族和实机权限仍待验收。

Pinned reference: [query and dispatcher](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c),
[NO_CHANGE and policy values](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/include/ipmitool/ipmi_chassis.h).
Protocol semantics and command privileges: [IPMI 2.0 specification](https://www.intel.com/content/dam/www/public/us/en/documents/product-briefs/ipmi-second-gen-interface-spec-v2-rev1-1.pdf),
section 28.8 and the command privilege table.
