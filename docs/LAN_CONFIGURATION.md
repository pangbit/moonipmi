# LAN configuration acquisition / LAN 配置采集

The unreleased `lan_parameter` and `lan_configuration` APIs acquire every parameter
read by the pinned ipmitool 1.8.19 `lan print` implementation. They retain raw values,
revisions and optional VLAN errors. This completes that parameter acquisition group,
not the `lan` command family, CLI formatting or full behavioral equivalence.

未发布 API `lan_parameter` 和 `lan_configuration` 可采集固定 ipmitool 1.8.19 `lan print`
读取的全部参数，保留原始值、修订字节及可选 VLAN 错误。这补齐该参数采集组，不代表 `lan`
功能族、CLI 格式或完整行为已经一致。

```moonbit
let header = client.lan_parameter(IpHeader, channel=1)
let parameters = client.lan_configuration(1, timeout_ms=10000)
// header.data excludes the revision; header.raw retains the complete response.
// Each result retains parameter, completion_code, optional field and raw bytes.
```

For command-specific completion handling, `lan_parameter_response()` returns the
read-only `Response` without decoding it, and `lan_channel_info()` accepts the
reference LAN range 1..14. The strict `lan_parameter()` behavior is unchanged.

需要按命令处理完成码时，`lan_parameter_response()` 返回未解释的只读 `Response`；
`lan_channel_info()` 接受参考 LAN 范围 1..14。严格 `lan_parameter()` 行为不变。

| `LanParameter` | Selector / 选择器 | Minimum data bytes excluding revision / 不含修订的最小数据长度 |
|---|---|---|
| `SetInProgress` | 0 | 1 |
| `AuthenticationSupport` | 1 | 1 |
| `AuthenticationEnables` | 2 | 5 |
| `AddressSource` | 4 | 1 |
| `Address` | 3 | 4 |
| `SubnetMask` | 6 | 4 |
| `MacAddress` | 5 | 6 |
| `SnmpCommunity` | 16 | 18 |
| `IpHeader` | 7 | 3 |
| `ArpControl` | 10 | 1 |
| `GratuitousArpInterval` | 11 | 1 |
| `DefaultGatewayAddress` / `DefaultGatewayMac` | 12 / 13 | 4 / 6 |
| `BackupGatewayAddress` / `BackupGatewayMac` | 14 / 15 | 4 / 6 |
| `VlanId` / `VlanPriority` | 20 / 21 | 2 / 1 |
| `CipherSuiteCount` | 22 | 1 |
| `CipherSuites` | 23 | 1 reserved byte, then returned IDs / 一字节保留值，后接返回 ID |
| `CipherPrivileges` | 24 | 9 |
| `BadPasswordThreshold` | 26 | 6 |

`LanParameterField` exposes the parameter, complete revision byte, all data after
the revision and the entire response. Additional bytes are retained. Short known
layouts and nonzero completion codes fail single-field decoding. Cipher-suite
count and ID blocks remain separate raw values. The later [LAN policy decoders](LAN_POLICY.md)
interpret their normal counted layouts, privilege nibbles and lockout policy.
The [IPv4 header and ARP decoders](LAN_IPV4_HEADER_ARP.md) cover parameters 7,
10 and 11 with an exact millisecond interval. The SDK retains the raw SNMP bytes.
The CLI displays bytes up to the first NUL. Reading advertisements changes no algorithm, authentication,
account, password or privilege setting.

`LanParameterField` 返回参数、完整修订字节、修订后的全部数据及整个响应，多余字节也保留。
短于已知布局或非零完成码使单项解码失败。套件计数和 ID 块分别保留为原始值，后续
[LAN 策略解码](LAN_POLICY.md)补齐正常计数布局、权限半字节及锁定策略。
[IPv4 头和 ARP 解码](LAN_IPV4_HEADER_ARP.md)补齐参数 7、10、11，保留精确的毫秒间隔。
SDK 保留完整 SNMP 原始字节，CLI 显示首个 NUL 之前的内容。
读取声明值不会改变算法、认证、账户、密码或权限配置。

Requests are exactly `0c/02 [channel, selector, 0, 0]`, on explicit channels 1..14.
The single-field API defaults to 14 and sends no medium query. The combined API
requires a channel, performs the reference's two `06/42` LAN-medium checks (4 or 6),
and reads the table in order: at most 23 commands. It preserves the requested
channel even if a preflight reports another number. Only VLAN ID/priority nonzero
completions become absent fields, with the original error code/data retained;
all other failures stop acquisition. Invalid successful responses also stop it.

请求恰为 `0c/02 [channel, selector, 0, 0]`，显式通道范围 1..14。单项默认通道 14，不预查
介质；组合读取必须指定通道，先按参考执行两次 `06/42` LAN 介质检查（4 或 6），再按表顺序
读取，最多 23 次命令。预查报告不同通道也保留原请求目标。仅 VLAN ID/优先级非零完成码会变成
缺失字段，同时保留准确错误码和数据；其他失败及成功但坏格式的响应都会停止采集。

The combined deadline defaults to 10000 ms, accepts 1..60000, and covers all reads.
Failures abort the local session without partial configuration. There are no locks,
retries, set/commit requests, or atomic-snapshot guarantees. SNMP community and
policy bytes can be sensitive; callers choose whether and where to display them.
[Alert destinations](LAN_ALERTS.md) have a separate read-only API. The
[`lan_configuration_auto` API](LAN_DISCOVERY.md) discovers a channel before this
acquisition. IPv6 reads use separate commands. This API does not write LAN settings.
Hardware behavior remains unverified.

组合整体时限默认 10000 ms，允许 1..60000，覆盖全部读取；失败时中止本地会话，不返回部分配置。
不加锁、不重试、不发送设置/提交，也不保证原子快照。SNMP community 和策略数据可能敏感，由调用者
决定显示位置和方式。[告警目的地](LAN_ALERTS.md)有单独的只读 API。
[`lan_configuration_auto`](LAN_DISCOVERY.md) 可先发现通道再执行本采集。IPv6 读取使用其他命令。
此 API 不写入 LAN 配置，实机行为仍未验证。

The [read-only CLI](CLI.md) now implements `lan print` and `printconf`, including
reference SNMP `%s` bytes, counted IDs, partial text and completion/exit behavior.
The original field comparison covered 42 executions / 22 cases. The
[CLI checker](CLI.md) also covers failures at both selected-channel checks.
Fields too short to decode safely produce explicit errors.

[只读 CLI](CLI.md)现已实现 `lan print`/`printconf`，保留参考的 SNMP `%s` 字节、计数 ID、
部分文本及完成码/退出行为。原字段对照覆盖 42 次执行、22 个用例。
[CLI 检查器](CLI.md)也覆盖两次所选通道检查的失败。无法安全解码的短字段会明确报错。

## Focused evidence / 针对性证据

```sh
moon test lan_configuration_test.mbt lan_ipv4_wbtest.mbt phase2_wbtest.mbt lan_configuration.mbt --target native --deny-warn
moon build examples/diagnostics --target native --deny-warn
python3 tools/lan_configuration_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/examples/diagnostics/diagnostics.exe \
  --output _build/lan-configuration-comparison.json
```

The checker defines **130 client executions across 72 leaves**. It covers six
read-sequence projections, 29 raw projections, nine rejection and sequence
projections, four optional completions, four extra-byte field projections,
12 local boundaries and eight short-response observations. It compares all
21 combined fields against individual reference raw reads. Named `print`,
`printconf` and `-c` executions check acquisition order.

检查器定义 **130 次客户端执行、72 个叶项**，覆盖 6 项读取顺序、29 项 raw、9 项拒绝与顺序、
4 项可选完成码、4 项额外字节字段、12 项本库边界及 8 项短响应观察。组合读取的 21 项数据逐一与
参考 raw 请求对照。`print`、`printconf` 与 `-c` 用于核对采集顺序。

The [IPv4 history and remaining cases](LAN_IPV4.md) and [decision register](PARITY_DECISIONS.md)
retain partial stdout, short responses and security/CLI decisions. C04 remains
partial/divergent. Pinned source:
[ipmi_lanp.c](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp.c).

[IPv4 历史与未完成项](LAN_IPV4.md)及[裁决汇总](PARITY_DECISIONS.md)继续保留部分输出、短响应及
安全/CLI 事项，C04 仍为部分实现/存在差异。
