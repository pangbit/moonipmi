# Selected LAN IPv4 reads / 选定 LAN IPv4 配置读取

Two unreleased APIs read ten commonly used address/gateway/VLAN parameters over
the existing suite-17/User session. They use only Get LAN Configuration Parameters
(`0c/02`) and, for the combined operation, Get Channel Info (`06/42`). No set,
configuration lock/commit, ARP suspension or counter clear is sent. This is a
selected configuration view, not a complete implementation of `lan print`.

两个未发布 API 在既有 suite 17/User 会话中读取十项常用地址/网关/VLAN 参数，只使用
Get LAN Configuration Parameters（`0c/02`），组合读取还使用 Get Channel Info（`06/42`）。
不发送设置、配置锁定/提交、ARP 暂停或统计清零。这是选定配置视图，并非完整 `lan print`。

```moonbit
let address = client.lan_ipv4_parameter(Address, channel=1)
let config = client.lan_ipv4_configuration(1, timeout_ms=10000)
// config.address, config.subnet_mask, config.mac_address are lossless byte fields.
// config.parameters retains every selected parameter's completion and raw data.
```

| `LanIpv4Parameter` | Selector / 选择器 | Data bytes, excluding revision / 不含修订字节的数据长度 |
|---|---|---|
| `AddressSource` | 4 | 1 |
| `Address` | 3 | 4 |
| `SubnetMask` | 6 | 4 |
| `MacAddress` | 5 | 6 |
| `DefaultGatewayAddress` | 12 | 4 |
| `DefaultGatewayMac` | 13 | 6 |
| `BackupGatewayAddress` | 14 | 4 |
| `BackupGatewayMac` | 15 | 6 |
| `VlanId` | 20 | 2 |
| `VlanPriority` | 21 | 1 |

`selector()` exposes each parameter's protocol number. Requests contain exactly
`[channel, selector, 0, 0]`: set and block selectors are zero. The public enum
does not provide arbitrary parameter access. Both APIs accept channels 1..14,
including 12/13, matching the reference LAN entry point rather than the separate
`channel` command's validator. The single-field API defaults to channel 14;
the combined API requires an explicit channel. For automatic selection and all
print parameter blocks, use the separate [LAN discovery APIs](LAN_DISCOVERY.md).

`selector()` 返回协议编号，请求恰为 `[channel, selector, 0, 0]`，集合/块选择器均为零。
公开枚举不提供任意参数访问。两个 API 均接受 1..14（含 12/13），与参考 LAN 入口一致，
区别于独立 `channel` 命令。单字段默认通道 14，组合读取要求显式通道；自动选择及全部 print
参数块可使用单独的 [LAN 发现 API](LAN_DISCOVERY.md)。

## Values and consistency / 返回值与一致性

`lan_ipv4_parameter` performs one parameter read without medium preflight.
`LanIpv4Field` retains the parameter, full revision byte, data bytes and complete
raw response including revision. Successful responses need at least the listed
size plus one revision byte. `data` contains the known field prefix; `raw` also
retains any extra bytes, matching reference acceptance without changing decoded
address/VLAN widths. All nonzero completion codes are errors,
including VLAN failures. `Response::lan_ipv4_parameter(parameter)` is public for
offline decoding. A parameter revision is not a whole-configuration generation;
different revision bytes are retained without requiring equality.

单字段 API 不预查通道类型，只读一个参数。`LanIpv4Field` 保留参数、完整修订字节、数据及
包含修订字节的完整原始响应。成功响应至少为表中长度加一；`data` 为已知字段前缀，`raw` 还保留
多余字节，与参考的接受行为一致且不改变地址/VLAN 解码宽度；所有非零完成码（包括 VLAN）
均作为错误。对应响应解码器公开供离线使用。参数修订不是整个配置的版本号，不要求各参数
修订字节相同。

`lan_ipv4_configuration` first performs the reference's two LAN-medium checks;
both must report medium 4 or 6 with the exact nine-byte Channel Info layout.
It then reads the ten parameters in the table order, matching their relative
order within reference `lan print`. The original requested channel remains the
target even if an info reply reports another number. No other LAN parameters
are fetched, including SNMP community, authentication policy and password policy.
Consequently it also lacks those other fields' failure points and side effects;
that scope difference is explicitly recorded below.

组合 API 先执行参考的两次通道类型检查，两次都必须以严格九字节格式报告类型 4 或 6。
随后按表中顺序读取十项，与参考 `lan print` 中这些项目的相对顺序一致；信息响应即使报告
不同通道，目标仍是调用者指定通道。不读取其他 LAN 参数，包括 SNMP community、认证和密码
策略。因此也没有其他字段的失败点与读取副作用，下文明确记录这一范围差异。

The configuration exposes the low four source bits, four-byte IPv4/mask/gateway
values, six-byte MACs, optional `LanVlan { enabled, id }` and optional priority.
The VLAN ID is the low 12 little-endian bits and its enabled flag is bit 7 of the
second data byte; priority uses the low three bits. A disabled VLAN keeps its
reported ID. Unknown sources, zero/all-one addresses, unusual masks, and VLAN IDs
0/4095 are retained as reported rather than validated as proposed settings.
No reachability, valid topology or ability to apply these settings is inferred.
Reserved bits stay available in each result's raw data.

配置返回来源低四位、四字节 IPv4/掩码/网关、六字节 MAC、可选 VLAN（使能和 ID）及可选优先级。
VLAN ID 为小端低 12 位，使能取第二字节第 7 位，优先级取低三位。禁用 VLAN 仍保留其 ID。
未知来源、全零/全一地址、特殊掩码和 VLAN 0/4095 均按报告保留，不按“待写配置”验证，不推断
可达性、网络拓扑有效性或配置写入权限；各结果的原始值保留其他位。

Only the combined read tolerates nonzero completion codes for VLAN ID and priority,
matching reference `lan print` omission behavior. The field becomes `None`, and
`parameters` retains the exact code and error-response bytes. This does not mean
VLAN is disabled or unsupported: permission denial is also preserved this way.
A successful disabled VLAN is `Some` with `enabled=false`. Invalid lengths on
successful VLAN replies remain errors. Any nonzero completion on the eight
required parameters fails the operation, including 0x80, 0xc9 and 0xcc; the
reference's actual implementation also fails there despite a contrary helper comment.

仅组合读取容忍 VLAN ID/优先级的非零完成码，与参考省略这些失败字段的行为一致。对应字段
变为 `None`，`parameters` 保留准确完成码及错误响应字节；这不代表 VLAN 禁用或不支持，
权限拒绝也如此保留。成功的禁用 VLAN 是 `Some` 且 `enabled=false`；成功但长度错误仍失败。
其余八个必需参数的任意非零完成码均使操作失败，包括 0x80/c9/cc；参考实际实现也会失败，
不能依赖其辅助函数注释中相反的描述。

The combined read has at most 12 commands and one overall deadline (default
10000 ms, range 1..60000). Mandatory failures, malformed success data, medium
failures and timeouts abort the local session and return no partial configuration.
The single-field method uses the existing exchange deadline/error contract.
No locks or revision comparison make this atomic: values can change between reads.
No automatic retry, fallback or authentication change is introduced.

组合读取最多 12 次命令，共用整体时限（默认 10000 ms、范围 1..60000）。必需字段失败、成功
坏响应、类型检查失败和超时都会中止本地会话，不返回部分配置；单字段沿用既有交换时限/错误
合同。没有锁定或修订比较来保证原子性，字段可能在读取间变化；未新增自动重试、回退或认证变更。

## Validation and retained differences / 验证与保留差异

After building the [fixed unpatched reference](IPMITOOL_REFERENCE.md):

构建[固定无补丁参考](IPMITOOL_REFERENCE.md)后执行：

```sh
moon test --target native --deny-warn
moon build --target native --deny-warn
python3 tools/lan_ipv4_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/examples/diagnostics/diagnostics.exe \
  --output _build/lan-ipv4-comparison.json
```

The selected-field checker defines
**278 actual-client executions / 151 leaves**: **64 selected-field projections,
30 raw projections, 14 rejection projections, 12 moon-only boundaries, 23
differences and 8 short-response observations**. All ten single-field requests,
revision bytes, source/priority masks, VLAN enable/ID edges, addresses, channels,
both preflight rejection positions, optional completion codes, mandatory failures,
malformed responses and overall deadlines are exercised. `printconf` and `-c`
are compared only for the selected fields. This is not exhaustive coverage.

选定字段检查器定义 **278 次实际客户端执行、151 个叶项**：
**64 项选定字段映射、30 项 raw、14 项拒绝映射、12 项本库边界、23 项差异及 8 项短响应观察**。
覆盖十个单字段请求、修订字节、来源/优先级掩码、VLAN 使能/ID 边界、地址、通道、两次预检查
拒绝位置、可选完成码、必需字段失败、坏响应和整体时限。`printconf` 与 `-c` 也仅比较选定字段，
不是穷尽覆盖。

The original 23 differences comprise 16 partial-output cases, four ignored extra-byte
cases and three read-scope cases. Full reference print can fail on unselected
set-in-progress, SNMP or cipher-support reads while this API succeeds. Eight
short-response cases record reference output without assuming values outside the
supplied bytes are stable. These are retained in the [decision register](PARITY_DECISIONS.md).
The report stores full stdout/stderr bytes, exits, argv, binary/profile identities,
request/response traces and timings, including all extra reference reads. The
`PASS_SELECTED_FIELD_PROJECTION` name deliberately limits each successful claim.

原 23 项差异包括 16 项部分输出、4 项忽略额外字节和 3 项读取范围差异。完整参考 print 在未选取的
配置事务状态、SNMP 或套件支持字段被拒绝时可能失败，而本 API 成功。8 项短响应只记录参考输出，
不假定超出返回字节的值稳定。它们继续列入[裁决汇总](PARITY_DECISIONS.md)。报告保留完整输出
字节、退出码、调用、构建/profile 身份、请求/响应及耗时，包含参考额外读取；成功状态名明确
限定为选定字段映射。

## Incremental correction / 增量修正

The [configuration acquisition checker](LAN_CONFIGURATION.md) covers four
IPv4 layouts with extra bytes and eight short responses. Complete field
prefixes decode while `raw` retains trailing bytes. Short responses remain
rejected.

[配置采集检查器](LAN_CONFIGURATION.md)覆盖四种含额外字节的布局和八种短响应。完整字段前缀
可以解码，`raw` 保留尾随字节。短响应仍被拒绝。

| Original category / 原类别 | Current state / 当前状态 |
|---|---|
| 4 extra-byte rejections / 额外字节拒绝 | Corrected and remeasured / 已修正并实测 |
| 16 partial-output cases / 部分输出 | Retained for API/future CLI contract review / 保留，等待 API/未来 CLI 合同裁决 |
| 3 read-scope cases / 读取范围 | Still true for this selected API; the new 21-parameter API now reads/stops at those failure points / 本选定 API 仍有该差异；新增 21 参数 API 已读取这些字段并在对应失败点停止 |
| 8 short-response observations / 短响应观察 | Retained with complete-layout checks / 保留，并继续校验完整布局 |

Use `lan_configuration` for acquisition of all reference print parameters. This
selected API remains available with its smaller scope; neither implements full
CLI output. Authentication/fallback/privilege decisions are unchanged.

采集参考 print 全部参数可使用 `lan_configuration`。本选定 API 仍保留较小范围；两个 API 都不实现
完整 CLI 输出。认证、回退及权限事项未改变。

The earlier Linux and macOS jobs included this synthetic peer comparison.
The current offline workflow skips it.
C04 remains partial or divergent. Full configuration semantics, IPv6, writes,
compatible CLI output and real-device behavior remain open.
[LAN alert reads](LAN_ALERTS.md) and [LAN discovery](LAN_DISCOVERY.md) have
dedicated checkers.

旧版工作流在 Linux 和 macOS 上都配置了合成对端对照。当前离线流程不运行此对照。
C04 仍有缺项或差异，完整配置语义、IPv6、写入、
兼容 CLI 输出及实机行为仍待完成。[告警读取](LAN_ALERTS.md)和 [LAN 发现](LAN_DISCOVERY.md)有独立检查器。

Pinned sources: [LAN reads and print behavior](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp.c),
[parameter numbers](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/include/ipmitool/ipmi_lanp.h).
