# Boot mailbox block reads / 启动邮箱块读取

The SDK adds `Client.boot_mailbox_block(block)` and
`BootParameter.boot_mailbox_block()`, returning `BootMailboxBlock`. This is one
explicitly selected binary block, including block zero and its IANA number.
It reuses the existing Get System Boot Options read. A later [explicit hex CLI](BOOT_MAILBOX_CLI.md)
extends the current CLI range to 0..7 and adds `bootmbox get block n`; text and
enumeration remain missing. The evidence below retains this SDK batch's identity.

SDK 新增上述单块读取和解码接口，覆盖零号块及其 IANA 数值与其他块的二进制内容，复用既有读取。
后续[显式十六进制 CLI](BOOT_MAILBOX_CLI.md)将当前范围扩至参数 0–7，并加入 `bootmbox get block n`；
文本/枚举仍缺，下文保持本 SDK 批次证据身份。

## Fixed reference behavior / 固定参考行为

In fixed ipmitool 1.8.19, these explicit hex-output commands each send one
`00/09` request `[07, block, 00]`:

```text
chassis bootparam get 7 [set-selector]
chassis bootmbox get block <block>
```

The mailbox block number occupies the **set selector**, not the request's third
block-selector byte. `bootparam get` defaults the set selector to zero and ignores
later arguments. Its parameter byte also accepts the reserved high bit, as
already documented for the generic read.

块编号位于 **set selector**，第三个 block-selector 字节固定零。`bootparam get` 默认读零号块，
其后多余参数按参考忽略；参数编号高位的处理沿用已有通用读取说明。

`bootmbox get [text] [block <block>]` uses hex output by default. With no explicit
block, it reads selectors 0..255 until a failed read; any failure after block zero
ends enumeration with success, and out-of-range diagnostics are suppressed there.
Its signed-short block parser treats negative values as enumeration and casts
nonnegative values to a byte. The optional text mode stops printing at the first
NUL. Block-zero output also resolves the IANA manufacturer's name.

`bootmbox get` 默认十六进制输出；无显式块时按 0..255 枚举，首块后任意读取失败都会结束并返回
成功，其中越界诊断被抑制。参考以有符号 short 解析块编号，负数表示枚举，非负数转字节。
可选 `text` 模式输出至首个 NUL；零号块还解析 IANA 厂商名称。

This increment implements neither that enumeration/error contract nor text/name
rendering. The complete IANA name-data layer is still absent, and exposing only
nonzero blocks as a supposedly complete CLI would omit block zero. Explicit SDK
reads cover both layouts without adding a display policy or automatic reads.

本批不实现上述枚举/错误契约或文本/名称输出。完整 IANA 名称数据层仍缺，不能以仅支持非零块
冒充完整 CLI；显式 SDK 读取同时覆盖两种布局，不新增展示策略或自动读取。

## Returned fields / 返回字段

| Field / 字段 | Meaning / 含义 |
| --- | --- |
| `version`, `invalid` | Complete response version and invalid/locked bit / 完整版本字节及无效/锁定位 |
| `block` | Returned eight-bit selector, not an assumed request echo / 实际响应的八位块编号 |
| `manufacturer_id` | Block zero: unsigned little-endian 24-bit IANA number; other blocks: `None` / 零号块小端 24 位无符号 IANA，其他块为空 |
| `data` | All content after the block byte and, for zero, the three IANA bytes / 去除块编号及零号块 IANA 后的全部内容 |
| `raw` | Complete boot-parameter response, including both header bytes / 含两个响应头字节的完整原始响应 |

The nominal mailbox block carries sixteen bytes after its selector; block zero
uses three for IANA and thirteen for content. Like the reference hex parser, the
decoder retains variable-length returned content, including empty content and
extra bytes. It requires the parameter-7 layout, a block byte and, for zero,
three IANA bytes before accessing them. It does not truncate, pad, decode text,
resolve names or reject a returned block that differs from the request.

通常块编号后有十六字节：零号块三字节 IANA、十三字节内容。按参考十六进制解析保留变长内容，
包括空内容和额外字节；读取字段前只检查参数 7 布局、块编号和零号块 IANA 必需字节。
不截断、填充、转文本、查名称，也不假定响应块编号必须与请求相同。

Inside an existing authorised async client flow:

```moonbit
let block = client.boot_mailbox_block(0)
// Use block.manufacturer_id and block.data as binary application data.
```

The block argument is a required `Byte`; there is no implicit enumeration.
This command requires **Operator** in the specification. The existing User
session, authentication and fallback policy are unchanged. Mock success cannot
establish real-BMC permission acceptance. No `00/08`, acknowledgement, mailbox
write, boot selection, power action or reset is performed.

块编号是必填 `Byte`，不隐式枚举。规范仍要求 **Operator**；现有 User 会话及认证/回退策略不变，
mock 成功不能证明实机权限通过。无 `00/08`、确认、邮箱写入、启动设置、电源或复位动作。

## Focused evidence / 针对性证据

```sh
moon test boot_mailbox_test.mbt boot_mailbox.mbt boot_options_test.mbt boot_options.mbt \
  --target native --deny-warn --frozen
python3 tools/diagnostics_fields_check.py --boot-mailbox \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/examples/diagnostics/diagnostics.exe \
  --output _build/boot-mailbox-comparison.json
```

The separate mode has 64 executions / 27 leaves: sixteen SDK field/raw/read
comparisons against **both** actual reference hex commands, two affected boot
regressions, three retained differences and six local boundaries. It uses only
synthetic binary content on isolated loopback. Manufacturer numbers are checked;
the reference's name text is kept in raw evidence but excluded from SDK parity.
This is API/field evidence, not a parameter-7 CLI implementation or text/mailbox
enumeration acceptance.

独立模式含 64 次执行、27 个叶项：16 项 SDK 字段/raw/请求同时对照两个真实参考十六进制入口，
2 项启动读取回归、3 项保留差异和 6 项本库边界。仅合成二进制数据及独立回环；核对厂商数值，
名称文本保留在原始证据中但不计入 SDK 对齐。本批是 API/字段证据，不是参数 7 CLI 或文本/枚举验收。

The checked boundaries include required fields, reported layout, completion
diagnostics, local abort versus remote close, and the session lookup bit.
Operator hardware permission remains unverified.

边界包括必需字段、响应布局、完成码诊断、本地中止与远端关闭差异及会话 lookup 位。
Operator 实机权限仍待验证。

Pinned reference: [mailbox layout, parser and read commands](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c).
