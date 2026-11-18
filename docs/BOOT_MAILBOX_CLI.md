# Explicit boot mailbox hex CLI / 显式启动邮箱十六进制 CLI

The read-only CLI now implements the complete normal **explicit single-block
hex-output** flow for these fixed ipmitool 1.8.19 commands:

```text
chassis bootparam get 7 [set-selector]
chassis bootmbox get block <nonnegative-short>
```

It reuses the reviewed [parameter read and mailbox decoder](BOOT_MAILBOX.md).
The current `bootparam get` CLI range is 0..7. The second spelling requires an
explicit block; automatic enumeration and text mode remain unavailable. This
does not establish full `bootmbox`, chassis or CLI acceptance.

只读 CLI 接入上述两个命令的完整正常**显式单块十六进制输出**流程，复用已审 API。
当前 `bootparam get` 支持 0–7；`bootmbox` 必须显式指定块，不支持自动枚举或文本模式。
本批不是完整邮箱、机箱或 CLI 验收。

## Syntax and read / 语法与读取

Command words are case-sensitive. `bootparam get` range-checks the parameter
byte before clearing its high bit, so 7/135 select parameter 7. Its optional
set selector is an unsigned byte, default zero. In `bootmbox get block n`, the
reference parses a signed short and casts a nonnegative value to a byte:
0..32767 are accepted and only their low eight bits select the block. Negative
values request reference enumeration and are rejected here before connecting.
The existing decimal/octal/hex/sign/leading-ASCII-space number syntax applies.
Later words are ignored as in these reference paths, without running another
command or changing the request's third byte.

命令词区分大小写。`bootparam` 参数先检查字节范围再清高位，7/135 均读取参数 7；可选 set
selector 是无符号字节，默认零。`bootmbox` 按参考接受 0..32767 并取低八位为块编号；
负数在参考中表示枚举，本库在连接前拒绝。数值语法沿用既有十进制/八进制/十六进制、符号及
前导 ASCII 空白。后续词按参考忽略，不执行额外命令或改变第三个请求字节。

Each accepted command sends exactly one `00/09 [07, block, 00]`. The mailbox
block is the request's **set selector**. Output uses the returned selector,
including a different returned block. There is no `00/08`, acknowledgement,
mailbox write, boot selection, reset or power action. The specification requires
Operator; the existing User privilege/authentication policy stays unchanged.
Loopback success cannot establish real-device permission acceptance.

每条命令仅一次 `00/09 [07, block, 00]`，块编号位于 **set selector**；输出使用实际响应块编号。
无设置、确认、邮箱写入、启动选择、复位或电源动作。规范要求 Operator，现有 User/认证策略
不变，回环成功不能证明实机权限通过。

## Name data and complete output / 名称数据与完整输出

For parameter 7 only, `IPMI_IANA_FILE` can name an explicit local
`enterprise-numbers` file. It is read before connecting. Decimal PEN numbers
start at column zero; the next line has exactly two leading spaces followed by
the organisation name. First duplicates win, and name bytes are preserved
without UTF-8 conversion, stopping at NUL as in the reference. The reference's
fixed `Unknown`/`Unspecified` entries take precedence; its technical debug name
is used only when absent from the supplied file. Other numbers use uppercase
`Unknown (0x...)`, with at least two hex digits.

仅参数 7 可通过 `IPMI_IANA_FILE` 指定本地 `enterprise-numbers` 文件，在连接前读取。
十进制 PEN 从行首开始，下一行以恰好两个空格缩进厂商名；重复编号取首项，保留原始名称字节，
按参考在 NUL 处截止。固定 Unknown/Unspecified 优先，技术调试名称仅在文件未定义时补充；
其余未知编号按参考大写十六进制回退。

The later [default-name loader](IANA_NAMES.md) adds user/system search and reuses
this parser; the original 95/56 evidence below remains the explicit-file batch.

后续[默认名称加载](IANA_NAMES.md)补上用户/系统搜索并复用解析；下文 95/56 保持原显式文件批次身份。

For example, with the selected synthetic registry's 343 entry, block zero prints:

```text
Boot parameter version: 1
Boot parameter 7 is valid/unlocked
Boot parameter data: 00570100
 Selector       : 0
 IANA PEN       : 343 [Synthetic fixture vendor]
 Block Data     :
```

The last line also has one space after the colon. Normal block-zero data has
three little-endian IANA bytes and thirteen content bytes; subsequent blocks
have sixteen content bytes. The complete raw dump includes the selector and
IANA bytes, while `Block Data` excludes them. Variable/empty/extra returned
content is preserved. Binary mailbox content is rendered as hex, including
NUL/high-bit bytes. Successful results close the session and exit zero.

末行冒号后仍有一个空格。零号块通常为三字节小端 IANA 加十三字节内容，后续块通常含十六字节
内容。raw 保留编号/IANA，Block Data 只显示内容；空、变长和额外字节均保留，二进制以十六进制
显示，成功结果关闭会话后退出零。

The file setting is a minimal data-source extension, not ipmitool's runtime
option. No registry is bundled or downloaded. At this increment, with no setting, only fixed and
unknown names are used; an unreadable explicitly selected file fails before
network traffic. The reference's HOME/configured system-path search and
missing/empty/malformed-registry failure behavior are not implemented or
certified. Accordingly, matching name output requires the same supplied data;
default registry discovery/data/diagnostics remain a compatibility gap. The
tests use a one-entry synthetic registry, not an authoritative IANA snapshot.

该文件设置是最小数据源扩展，不是 ipmitool 的运行选项；不附带或下载注册表。该增量时未设置只用
固定/未知名称，显式文件不可读时在网络前失败。参考 HOME/系统路径搜索及缺失、空或畸形文件
的失败行为未实现/验收；名称一致需要相同数据，默认发现/数据/诊断仍有差距。测试表仅为一项
合成数据，不是完整权威 IANA 快照。

## Evidence and remaining scope / 证据与剩余范围

```sh
python3 tools/chassis_cli_check.py --boot-mailbox \
  --iana-file _build/ipmitool-reference/data/enterprise-numbers \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/boot-mailbox-cli-comparison.json
```

The separate actual-CLI mode has 95 executions / 56 leaves: 32 complete normal
byte-output/exit/read matches, three affected parameter-0/5/6 regressions, four
retained differences (completion 80/d4, reported-layout mismatch and default
registry absence) and seventeen local boundaries/rejections. It is separate
from the prior 64/27 SDK projections. All mailbox content and credentials are
synthetic on isolated loopback. Native name/parser/formatter tests also check
duplicate/indentation/NUL/non-UTF-8 name handling; only the selected normal
synthetic registry receives direct reference comparison.

独立真实 CLI 模式含 95 次执行、56 个叶项：32 项完整正常字节输出/退出/读取一致、3 项参数
0/5/6 回归、4 项保留差异（完成码 80/d4、响应布局、默认表缺失）及 17 项本库边界/拒绝。
与此前 64/27 SDK 投影分开，邮箱内容和凭据均为独立回环合成数据。原生测试还覆盖名称解析
边界；直接参考对照的名称数据范围仅为指定的正常合成表。

[Default IANA registry lookup](IANA_NAMES.md) supports user and system paths.
Complete registry supply and installation, initialization failures, other mailbox
formats, enumeration, layout and cleanup differences, and Operator hardware
permission remain open.

[默认 IANA 注册表查找](IANA_NAMES.md)支持用户和系统路径。完整表供应与安装、初始化失败行为、
其他邮箱格式、枚举、布局与清理差异以及 Operator 实机权限仍待完成。

Reference: [mailbox commands](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c),
[IANA loading and fixed names](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_strings.c),
[unknown-name formatting](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/helper.c).
