# Management identity CLI / 管理控制器身份命令行

`mc info` and its `bmc info` alias now use the existing `GetDeviceId` API for
one empty-payload Application `06/01` read. Both accept the reference's ignored
trailing arguments and retain its text output under `-c`. Success prints the
complete normal response and closes the session before exit 0. No reset,
watchdog action, enable change or authentication-policy change is added.

`mc info` 及 `bmc info` 复用已有 API，仅执行一次无参数 `06/01` 读取；按参考忽略尾随参数，
`-c` 仍输出文本。正常结果完整输出并关闭会话后退出 0，不新增复位、看门狗操作、使能修改或认证变更。

The normal layout is the existing decoder's 11 required bytes or 15 bytes with
all four auxiliary firmware bytes. The CLI prints device ID, low-nibble device
revision, decimal major/hexadecimal minor firmware revision, hexadecimal IPMI
version nibbles, little-endian manufacturer/product IDs, their names,
availability, device-SDR flag and all eight additional-support bits in low to
high order. Four auxiliary bytes are printed individually only for the
15-byte response, including the reference header's trailing space. Advertised
capabilities do not prove independent device support.

正常布局沿用 11 字节或含完整四字节辅助固件信息的 15 字节解码。输出设备编号、修订低半字节、
十进制固件主版本及十六进制次版本、IPMI 版本半字节、小端制造商/产品编号及名称、可用状态、
Device SDR 标志和从低到高的八项能力。辅助固件逐字节显示，保留参考标题的尾随空格；能力声明不代表独立验证。

## Compare firmware in two saved reports

When you can identify the two captures as belonging to the same device, pass
the earlier and later Get Device ID replies in that order. Each file starts
with the direct LUN-0 reply header `1c 01`, the completion code, and the
existing decoder's 11 or 15 payload bytes for a successful report.

```sh
moonipmi mc compare-firmware --same-device \
  examples/device_firmware/before.rsp examples/device_firmware/after.rsp
```

```text
Reported firmware revision: 2.07 -> 2.10
Reported auxiliary revision: not reported -> 00 01 23 45
```

The command prints changed revision fields, or a single line when the reported
fields match. The minor revision retains both BCD digits. Auxiliary bytes are
displayed in wire order. A missing auxiliary field and four reported zero bytes
are distinct. The SDK exposes both reports through
`compare_saved_device_firmware(before, after, same_device=true)`.

Use `--json` to write one comparison object to stdout.

```sh
moonipmi mc compare-firmware --same-device --json \
  examples/device_firmware/before.rsp examples/device_firmware/after.rsp
```

```json
{
  "schema": "moonipmi.saved-firmware-diff/v1",
  "before": {"major": 2, "minor_bcd_hex": "07", "auxiliary": null},
  "after": {"major": 2, "minor_bcd_hex": "10", "auxiliary": [0, 1, 35, 69]},
  "revision_changed": true,
  "auxiliary_status": "not_comparable"
}
```

`minor_bcd_hex` is the raw minor byte in two lowercase hexadecimal digits.
`revision_changed` compares only the major and minor revisions. Each
`auxiliary` is either four byte values in wire order or an explicit `null`.
When either report omits the field, `auxiliary_status` is `not_comparable`.
When both report it, the status is `changed` or `unchanged`. Four reported
zeros are a value. A missing same-device declaration fails with empty stdout.

Supply the same-device declaration from your inventory records. Device,
manufacturer and product IDs do not uniquely identify a unit. The comparison
describes only what the two files report. It cannot establish the outcome or
timing of an update, image integrity, or the security impact of a revision.
[IPMI v2.0 §20.1](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf) · [ipmitool 1.8.19 display](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_mc.c#L438-L487)

## Names and attribution / 名称与来源

Manufacturer names use the shared [IANA loader](IANA_NAMES.md), including the
explicit `IPMI_IANA_FILE` extension and its byte-preserving parser. A selected
file can supply known names; missing default data produces fixed/unknown names
and remains a compatibility gap. No complete enterprise registry is bundled or
downloaded. Empty/malformed/missing-table failure differences are still open.

制造商名称使用共用 IANA 加载器，含显式文件扩展和字节保留解析；已选文件可提供名称，默认数据缺失时
仍回退固定/未知文本，这是兼容缺口。未附带或下载完整注册表，空表、畸形表及缺表失败差异继续未决。

Product names come from the **software's** `ipmi_oem_product_info` table in
fixed ipmitool 1.8.19, commit `19d78782d795d0cf4ceefe655f616210c9143e62`.
All 831 records are adapted in original order, covering its nine vendors and
preserving first-match duplicate behavior. Unknown pairs print
`Unknown (0xNN)` with uppercase hexadecimal, at least two digits. The fixed
table has no PICMG wildcard records. This completes that pinned product table,
not a current inventory of all manufacturers or products.

产品名来自固定参考软件内置表，831 条、九个厂商组及重复顺序均保留；未知组合采用至少两位大写十六进制。
该固定表无 PICMG 通配记录；覆盖的是这个版本的内置表，不是所有现有制造商或产品的清单。

The adapted table carries the original Sun copyright and BSD terms in
[NOTICE](../NOTICE) and [the full license](../licenses/ipmitool-BSD.txt), which
must accompany source and binary distributions. Its source-file SHA-256 is
`b1ae9ac52c19877e3aa507dbf17d25304eceb530b4446653f4606cb0d6d01e5f`.
The separately supplied IANA registry's distribution terms remain unresolved;
this software table does not resolve that data-supply blocker. No Homebrew
registry was copied and no system path configuration was changed.

改编表保留原 Sun 版权和完整 BSD 条款，源码及二进制分发均需附带。独立 IANA 注册表的供应/再分发许可
仍未解决，不能以软件表替代该许可；未复制 Homebrew 注册表或修改系统路径配置。

## Focused validation / 定向验证

`tools/mc_info_cli_check.py` defines 75 actual CLI executions / 41 leaves:

| Scope / 范围 | Leaves / 叶项 |
|---|---:|
| Complete normal `mc/bmc info` stdout/stderr/exit and request comparisons / 完整正常身份对照 | 26 |
| Affected global-enables, watchdog and mailbox regressions / 受影响回归 | 3 |
| Retained length/error/cleanup/default-data differences / 保留差异 | 5 |
| Local short-response, write-rejection and explicit-file boundaries / 本库边界 | 7 |

The normal cases include all nine vendor groups, duplicate names, unknown and
fixed names, non-UTF-8 manufacturer bytes, individual capability bits, both
layouts, auxiliary-byte extremes, firmware/version hex formatting and alias/
CSV/trailing-argument behavior. An offline check also compares all 831 adapted
records and the retained license text with the pinned local source (only final
blank-line padding is removed from the license).
The reference is unpatched except for a separately recorded directory-config
variant using authored synthetic registry data. Its normal login performs one
bootstrap Device ID probe before the command's own read; every raw request is
recorded, and that probe is distinguished from the single target read. Tests
use only a loopback mock, synthetic credentials and synthetic identity data.

覆盖九组厂商、重复/未知/固定及非 UTF-8 名称、能力位、两种长度、辅助字节边界、版本格式及别名选项；
离线逐条核对整张表和许可。参考仅使用独立记录的目录配置变体与合成名称表；登录身份探测与命令自身读取
分别核对，不隐去参考额外请求。所有验证仅用 loopback 模拟、合成凭据和合成身份。

The exact-length decoder rejects partial auxiliary lengths and extra bytes;
the reference accepts those selected responses. Completion-code diagnostics
and abort-versus-remote-close differ. Short unchecked reference reads are not
reproduced. These remain unresolved differences, alongside default IANA supply/
failure behavior and other older CLI/read/control gaps. The `lan print` CLI is
now implemented; only its unsafe short-tail behavior remains deliberately distinct.
C04/C05/C06/C08/C09/X07 stay P/D.

精确长度解码仍拒绝部分辅助字节和多余字节，参考接受本批对应样例；完成码诊断、失败后的本地中止与远端关闭
有差异，不复现参考短响应越界读取。默认名称供应/失败及其他旧 CLI/读写缺口仍未解决；`lan print` 已实现，
仅其不安全短尾部行为保留有意差异。

Reference: [Device ID output](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_mc.c),
[product table](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_strings.c),
[lookup](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/helper.c).
