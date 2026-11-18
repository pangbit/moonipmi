# LAN cipher and lockout policy reads / LAN 套件与锁定策略读取

The library now decodes the non-secret suffix of fixed ipmitool 1.8.19
`lan print`: parameters 22/23 (counted IDs), 24 (fixed-suite privileges), and
26 (bad-password threshold/intervals). These are independently useful typed
reads, not a `lan print` CLI. No algorithm selection, privilege change, password
test, policy write or SNMP read is added by these APIs.

库新增固定参考 `lan print` 末尾参数 22/23、24、26 的类型化解码及独立读取；它们可单独使用，
不是完整 print CLI，不选择算法、改变权限、测试密码、写策略或读取 SNMP。

```moonbit
let ciphers = client.lan_cipher_configuration(1, timeout_ms=10000)
let ids = ciphers.suites.ids
let limits = ciphers.privileges.maximum_privileges // Fixed suite IDs 0..14.
let policy = client.lan_bad_password_policy(channel=1)
// Every decoded value retains the original field, including revision/raw bytes.
```

`lan_cipher_configuration` sends exactly three `0c/02` requests with data
`[channel, 22/23/24, 0, 0]`, in that order, with one shared deadline (default
10000 ms, range 1..60000). It aborts on failure without returning a partial
configuration. `lan_bad_password_policy` sends only `[channel, 26, 0, 0]` and uses
the existing per-exchange timeout. Both accept channels 1..14, without medium
preflight, discovery, retries or a snapshot guarantee. The underlying raw
`lan_parameter` and all-21 acquisition APIs remain unchanged.

套件组按顺序仅发三次请求，共用整体时限；失败中止且不返回部分配置。密码策略仅单次读取，沿用交换时限。
两者显式通道 1..14，无介质预查、发现、重试或原子快照；既有单项 raw 和全部 21 参数采集行为不变。

## Complete normal layouts / 完整正常布局

| Parameter / 参数 | Decoded behavior / 解码 |
|---|---|
| 22 count + 23 IDs | Retain the full 8-bit advertised count; select `min(count, 16)` IDs after the reserved byte, as the reference does. Keep unused returned IDs in the original field. Require all selected IDs and at most 17 ID-data bytes. Never fill missing IDs. / 保留完整报告计数，按参考最多选择 16 个；未用尾部仍在 raw 中，不补缺失字节 |
| 24 privileges | Exactly 9 data bytes; preserve the reserved byte, decode 15 fixed-suite nibbles low-first, and retain the unused final high nibble. These slots refer to IDs 0..14, not positions in the advertised list. `symbols()` returns reference c/u/o/a/O for 1..5 and X otherwise, retaining numeric values separately. / 精确 9 字节；固定槽位 0..14，低半字节优先，不与列表位置混淆，保留未知值 |
| 26 lockout policy | Exactly 6 data bytes; flag bit0 is invalid-password disable, byte1 the threshold; two little-endian unsigned 16-bit intervals are multiplied by 10 seconds (maximum 655350). Preserve all flags/raw bytes. / 精确 6 字节，标志 bit0、阈值及两项小端十秒单位时间，保留全部原值 |

The offline `LanParameterField` methods expose the same decoders, so callers
with a previous 21-field acquisition can reuse them without more network I/O.
Unknown privilege nibbles remain numbers; X is the pinned display convention,
not evidence that a reserved value means a usable or negotiated privilege.

已有 21 项采集结果可直接调用字段解码方法，无需再读网络。未知权限值继续保留；X 只是固定参考的
显示约定，不把保留值解释为有效或已协商的权限。

## Full print inventory and decisions / 完整 print 盘点与裁决

| Normal print section / 正常段落 | Selectors / 参数 | Current position / 当前状态 |
|---|---|---|
| Set state, supported/enabled authentication | 0/1/2 | Raw acquisition exists; state text and all five per-role authentication masks still need CLI presentation / 已采集，状态文本及五个角色的认证位图仍待 CLI |
| Address source/IP/mask/MAC | 4/3/6/5 | Existing typed IPv4 view; CLI absent / 已有 IPv4 类型化视图 |
| SNMP community | 16 | Raw acquisition exists; reference `%s` plaintext, NUL and non-UTF-8 rendering policy remains open / 明文及 NUL/非 UTF-8 行为待裁决 |
| IP header, ARP control/interval | 7/10/11 | [Typed header and ARP reads](LAN_IPV4_HEADER_ARP.md) preserve masks, enable bits and exact intervals. The selected projection matches the reference's whole-second display. / 已有类型化掩码、使能位及精确间隔，并对照参考整秒显示。 |
| Default/backup gateway IP/MAC | 12/13/14/15 | Existing typed IPv4 view / 已有 IPv4 类型化视图 |
| VLAN ID/priority | 20/21 | Existing typed view and optional-completion preservation; short/extra/partial-output differences remain / 已解码，可选失败保留，短/多余字节与部分文本差异保留 |
| Counted cipher IDs, privilege table, lockout policy | 22/23/24/26 | Normal typed reads/decoders added here; whole CLI presentation still absent / 本批补齐正常解码与独立读取 |

The acquisition order remains `0,1,2,4,3,6,5,16,7,10,11,12,13,14,15,20,21,22,23,24,26`,
after two medium checks for explicit-channel `lan print`. The reference emits
earlier text as it reads. A failure at 22/23/24/26 leaves the previous prefix
(including the synthetic community in our tests) on stdout and exits nonzero;
the library returns a typed error. A complete CLI therefore still needs:

1. An explicit decision about displaying SNMP bytes, including NUL/non-NUL and
   non-UTF-8 data. No redacted/omitted field is presented as full compatibility.
2. Per-layout rules for missing counted IDs and short/extra fields. The new typed
   decoders reject incomplete/overlong ID layouts and non-9/non-6 policy layouts;
   reference print can read unreturned counted bytes or print None/Not Available.
   Raw bytes are retained; unchecked tail values are not invented.
3. Per-failure stdout/stderr/exit/cleanup rules, including preserving prior
   sections and later close failures. This batch does not change that contract.

参考边读边输出，后段失败仍留下此前文本及非零退出；库返回类型化错误。完整 CLI 仍需决定 SNMP 明文及
NUL/非 UTF-8、缺失计数字节及短/多余布局、每个失败位置的部分 stdout/stderr/退出/清理规则。
本批不读取真实 community、不放宽保护，也不将省略字段的输出称为完整兼容。

## Focused evidence / 定向证据

`tools/lan_policy_check.py` defines **65 executions / 38 leaves** per platform:
18 typed-field/selected-text projections, two affected raw API regressions,
seven retained differences and eleven local boundaries. The projections compare
all decoded fields/revisions/raw bytes and the exact selected reference suffix,
including privilege legend lines. They do not compare an actual moonipmi
`lan print` command. The reference reads all 21 synthetic fields; the new API
reads only 22/23/24 or 26 and never selector16. IDs include counts 0/1/15/16/17/255,
unused/duplicate IDs, all privilege values, reserved bits, interval byte order,
maximum intervals and channel/revision boundaries. Missing counted bytes are
checked only locally; no unchecked reference value is treated as correct.

每平台 65 次执行 / 38 叶项：18 类型化字段/选定文本投影、2 raw 回归、7 保留差异、11 本库边界。
逐项核对完整字段及参考后段文本，含图例；不是正式 print CLI 验收。参考仅读取全部合成参数，新 API
仅读本组且不请求参数16。缺失计数字节仅作本库边界，不将参考未返回值当正确结果。

The seven retained differences cover three extended-layout rejections versus
reference None/Not Available and four completion-error positions with partial
output and different diagnostics or cleanup. Native tests include the raw
layout regression. IANA data supply and license, authentication and Operator
hardware permission remain open.

七项保留差异涵盖三种扩展布局以及四个完成码失败位置的部分输出、诊断或清理行为。
原生测试含 raw 布局回归。IANA 数据供应与许可、认证和 Operator 实机权限仍待确认。

Reference: [pinned print and request behavior](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp.c).
