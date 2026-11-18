# IANA name lookup / IANA 名称查找

The mailbox and [`mc info`](MC_INFO_CLI.md) CLI share one name loader. For
parameter 7 and management identity it reads an `enterprise-numbers` file before opening a BMC session:

1. `IPMI_IANA_FILE`, if set, selects the existing explicit-file extension. An
   unreadable explicit file fails; it does not fall through to default paths.
2. Otherwise, when `HOME` is present, try
   `HOME/IANAUSERDIR/enterprise-numbers`.
3. If that file cannot be opened, try `IANADIR/enterprise-numbers`.

邮箱及 `mc info` CLI 共用同一加载器。参数 7 和管理身份在连接前读名称表：显式 `IPMI_IANA_FILE`
优先且不可读时直接失败；否则先按现有 `HOME` 查用户路径，打开失败才查系统路径。
不合并两份表，已打开的空文件或无有效记录的文件不会触发系统回退。

In fixed ipmitool 1.8.19, `HOME` is the runtime input. `IANAUSERDIR` and `IANADIR`
are **build-time** configure variables, not runtime environment overrides. The
project now accepts those same build inputs through its existing prebuild hook:

```sh
env IANADIR=/chosen/data IANAUSERDIR=.local/usr/share/misc \
  moon build cmd/moonipmi --target native --frozen
```

Their defaults are `.local/usr/share/misc` and `/usr/local/share/misc`, matching
upstream's default `/usr/local` prefix. An unset/empty build value selects that
default. A distributor with another prefix must configure `IANADIR`; the CLI
does not guess Homebrew or distribution-specific paths. Runtime changes to
these two variables do not change an already built executable. `HOME` is read,
never changed by the loader. `IPMI_IANA_FILE` remains a project extension rather
than an upstream runtime option.

参考中的 `HOME` 是运行时输入，另外两个目录变量是构建配置。本项目沿用相同构建变量和
上述默认值；空构建值也采用默认值。其他安装前缀需要配置系统目录，不猜测平台目录，
已构建产物不会因运行时同名变量而换目录。加载器不修改 HOME；显式文件变量仍是本库扩展。

The existing byte parser and lookup preserve column-zero decimal prefixes,
exactly two spaces before the following organisation name, the first duplicate,
NUL termination and non-UTF-8/CR name bytes. Fixed `Unknown` / `Unspecified`
entries precede file entries; the debug name follows file entries. Unknown
numbers use uppercase hexadecimal with at least two digits. An opened file is
authoritative even when it contains no useful records.

既有解析和查询保留十进制前缀、次行恰好两个空格、首个重复项、NUL 截止及非 UTF-8/CR 字节。
固定 Unknown/Unspecified 优先于文件，技术调试名称排在文件之后，未知编号使用至少两位
大写十六进制。已打开文件具有优先权，即使其中没有可用记录。

## Data supply and permission / 数据供应与许可

No registry is bundled, copied from a system installation or downloaded. The
existing frozen reference profile's single synthetic entry was created by
`tools/reference_build.py`; it is a test fixture, not an IANA snapshot. The new
folder fixtures are also authored synthetic data and are kept in ignored output
directories. They contain no real mailbox or credential data.

本项目不附带、复制系统安装表或下载注册表。既有参考 profile 的单条表由项目工具生成，
新文件夹具也完全合成并保存在忽略的输出目录；都不是权威 IANA 快照，不含真实邮箱或凭据。

A local provenance check found a registry in an installed Homebrew
`ipmitool 1.8.19_3` package. Its header names the IANA enterprise-numbers source
and says `last updated 2024-11-07`; its SHA-256 is
`685d46ffaee1a6471f04f2fa322cc2b6a2ea2d67ff1dd11ed1253b3d27f0251e`.
The package receipt/formula identify the package, and the formula and upstream
`COPYING` identify the **software** as BSD-3-Clause. The inspected local
materials do not separately establish registry-data redistribution terms.
Accordingly, that table was only inspected for provenance and was not copied,
packaged or used as the certified fixture. A complete, attributable data supply
and its redistribution terms remain unresolved. Software licensing alone is
not treated as permission to redistribute a separately obtained registry.

本机来源核查发现 Homebrew 上述版本附带一份表，其头部来源、更新日期及哈希如上。
安装记录与 formula 可定位包，BSD-3-Clause 是软件许可；已查看材料不能单独确认表数据
再分发条款。因此只核查来源，不复制、打包或用它冒充已验收数据源。完整可追溯数据供应及
其分发许可仍待解决，不把软件许可推定为外部表的分发许可。

## Focused evidence and limits / 定向证据与边界

`tools/chassis_cli_check.py --iana-defaults` defines 41 actual CLI executions /
22 leaves: fifteen normal default/explicit-source name matches, two affected
boot-parameter regressions, two retained differences and three local boundaries.
It checks full stdout bytes, stderr, exit and the single `00/09` read using
synthetic user/system files. User priority, no merging, missing/ENOTDIR fallback,
known/unknown/fixed names, duplicate/indentation/NUL/non-UTF-8/CR names and the
explicit extension are covered. Child processes either omit HOME or inherit
its unchanged real value; all writable registry fixtures stay in the project.
Twenty native CLI tests include the default path and file-selection tests.

新模式含 41 次真实 CLI 执行、22 个叶项：15 项名称正常一致、2 项启动回归、2 项保留差异、
3 项本库边界；逐项比较完整字节输出、错误、退出及单次读取，覆盖路径优先级与上述名称行为。
子进程仅省略 HOME 或继承真实原值，夹具均位于项目内；20 项原生 CLI 测试包含路径和选择测试。

The reference path variant changes the two directory macros in the generated
configuration, recompiles the pinned upstream `ipmi_strings.c` and relinks the
existing objects into a separate output directory. Its manifest records the
configuration, object and binary hashes. The base reference profile applies
to the base binary.

参考变体只调整生成配置中的两个目录宏，重新编译固定源码中的 `ipmi_strings.c`，再将现有对象
重链接到独立目录。清单记录配置、对象和二进制哈希。基础参考 profile 对应基础二进制。

Two open failure cases are explicit: after an empty or wholly malformed user
file is opened, upstream fails dictionary initialization before a session;
Moon currently retains fixed/unknown names and can continue. With both default
files unavailable, Moon also keeps that fallback; upstream missing-registry
diagnostics/allocation behavior is not reproduced. The explicit-file extension
still fails before connecting when its selected file is unreadable. These are
compatibility differences, not accepted parity exceptions. Other malformed or
oversized inputs, read errors and path-length limits are not certified here.

保留差异：打开空表或全无效表后，参考在会话前初始化失败，本库仍用固定/未知名称继续；
默认文件均不可用时，本库也保留该回退，未仿制参考的缺失诊断/分配行为。显式文件不可读仍在
连接前失败。这些是未解决的兼容差异，不是已批准例外，其他畸形/超长数据、读取错误和路径长度
也未在本批验收。

Full registry supply/install policy, mailbox
text/enumeration, old length/layout/diagnostic/cleanup differences and Operator
hardware permission remain open. Linux's base reference remains
`UNFROZEN_VERSION_ONLY`; Mac's profile cannot replace it. No remote CI, hardware
or complete CLI acceptance is inferred.

完整表供应/安装、邮箱文本/枚举、既有长度/布局/诊断/清理差异及
Operator 实机权限继续待办；Linux 基础参考仍为 UNFROZEN_VERSION_ONLY，不以 Mac profile 代替。

Reference: [default directory configuration](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/configure.ac),
[loader and name precedence](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_strings.c),
[separate registry installation](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/Makefile.am).
