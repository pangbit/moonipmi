# P1 reference builds and leaf evidence / P1 参考构建与叶用例

P1 is **in progress**. The source/configuration below and each measured executable are identified; the complete platform/dependency matrix is not frozen. No family has passed full parity. This work uses synthetic loopback peers and does not authorize hardware operations, state-changing development or publication.

P1 **进行中**。下列源码、配置及每次实际使用的二进制均有身份记录；全平台和依赖矩阵尚未冻结。没有任何功能族通过完整一致验收。本轮仅用本机模拟器，不授权真实设备操作、有状态控制开发或发布。

The reference build and comparison scripts run from the Git source checkout.

参考构建与对照脚本从 Git 源码检出运行。

## Build contract / 构建合同

`tools/reference_build.py` exports Git object `19d78782d795d0cf4ceefe655f616210c9143e62` from the supplied upstream checkout, ignoring working-tree edits. It builds both `ipmitool` and `ipmievd` without source patches or installation. It does not download IANA data. `lanplus-readonly-v1` enables `lan`, `lanplus`, `serial-basic` and `serial-terminal`, defaults to `lan`, enables all CLI options and SHA256, and disables readline, file-security and other interfaces. The name describes the test scope: the reference executable still contains upstream control commands.

脚本从指定上游仓库导出确切 Git 对象，忽略工作区改动；构建两个程序，不修改上游源码、不安装、不下载 IANA 数据。首个 profile 启用上述四个接口，默认 `lan`，启用全部 CLI 选项及 SHA256，禁用 readline、file-security 和其他接口。名称仅表示测试范围；上游二进制仍包含控制命令。

Build/runtime environment is explicit (`LC_ALL=C`, `TZ=UTC`); comparison subprocesses do not inherit credentials, user registry paths or loader overrides. The pinned synthetic enterprise registry contains only enterprise 343 named `Synthetic fixture vendor`; it is **not** the complete authoritative IANA registry. An empty registry makes this upstream version fail before authentication. OEM names outside this fixture and other data profiles remain unverified.

构建/运行环境明确固定；比较子进程不继承凭据、用户厂商表路径或动态库覆盖设置。固定的合成厂商表只含上述测试项，**不是**完整权威 IANA 数据。上游在空表时会在认证前失败。其他厂商名及数据 profile 仍待验证。

On macOS the build uses `-Wl,-no_fixup_chains`: the unmodified upstream packed Dell table otherwise fails to link with the tested Apple linker because it contains unaligned pointers. This recorded linker choice is not a source patch or proof of Dell functionality. Linux does not use the flag.

macOS 显式使用该链接选项：测试中的 Apple 链接器无法直接处理上游 Dell 紧凑结构表内未对齐的指针。该选项有记录，不是源码补丁，也不证明 Dell 功能通过。Linux 不使用该选项。

`profile.json` records source-archive, binary, daemon, config and data SHA-256; OS/architecture, compiler/autotools, OpenSSL version, configure/environment, enabled features and readable linked-library hashes. New profiles also record the five static archives used by the in-process adapter. `reference_profile.py` checks these files before execution. An explicit `--ipmitool` or PATH fallback is labelled `UNFROZEN_VERSION_ONLY`, never silently promoted. Implementation reports include the binary hash, Git commit, tree ID, committed source archive SHA-256 and dirty-tree flag. The archive hash identifies committed files, not uncommitted edits; dirty local runs are not exact-commit evidence. Historical CI artifacts apply only to the commit that generated them.

profile 记录源码归档、两个程序、配置、数据的哈希，以及系统/架构、工具链、OpenSSL、编译参数、特性和可读取动态库哈希；新 profile 还记录进程内适配器会链接的五份静态归档。运行前逐项核对。未提供 profile 的对照明确标记为仅版本号证据。实现端也记录二进制哈希、提交、树 ID、已提交源码归档 SHA-256 与工作区状态；归档哈希不标识未提交修改，本地未提交运行不能冒充精确提交证据，历史 CI 产物只对应生成它们的提交。

Toolchain packages and OS libraries are fingerprinted, not provided as a hermetic lock or guaranteed bit-for-bit rebuild. Build paths affect the binary/config hashes. Preserve each platform's profile and artifacts when comparing builds across machines. Other interfaces, readline builds, restricted options, file-security, crypto variants and full data snapshots remain P1 work.

工具链及系统库目前记录身份，并未提供封闭依赖锁或逐字节重构保证；路径会影响二进制及配置哈希。跨机器对照时，请分别保留各平台的 profile 和构建产物。其他接口、readline、受限选项、file-security、加密变体及完整数据快照仍属 P1 未完成项。

## Reproduce / 复现

Install C/OpenSSL 3/pkg-config plus Git, Python 3.9+, autoconf, automake and libtool (`glibtoolize` on macOS). Use a new output directory for each build; no `make install` is needed.

安装上述构建依赖；每次构建使用新的输出目录，不运行安装目标。

```sh
git clone --depth 1 --branch IPMITOOL_1_8_19 https://github.com/ipmitool/ipmitool.git _build/ipmitool-source
python3 tools/reference_build.py --source _build/ipmitool-source --output _build/ipmitool-reference
moon build --target native --deny-warn
python3 tools/reference_cases.py --reference-profile _build/ipmitool-reference/profile.json --output _build/reference-cases.json
python3 tools/diagnostics_check.py --reference-profile _build/ipmitool-reference/profile.json --moon-client _build/native/debug/build/examples/diagnostics/diagnostics.exe --output _build/diagnostics-comparison.json
```

The same `--reference-profile` argument is supported by `compare_clients.py`, `sdr_check.py`, `address_check.py` and the reference modes of `go_interop.py`. Reports/build logs stay under ignored `_build`; do not commit local paths, generated binaries or execution reports. The workflow at `3092964` configured reference builds and artifact uploads on Linux and macOS. The [offline review workflow](QUICKSTART.md#offline-review) uses recorded outputs and has no artifact upload step.

原三读、SDR、地址校验及 `go_interop.py` 的参考模式也接受同一参数。报告及日志留在忽略目录，不提交本机路径、二进制或执行报告。`3092964` 的工作流在 Linux 和 macOS 上配置了参考构建和产物上传。本分支的[离线审阅工作流](QUICKSTART.md#offline-review)使用已记录的输出，无产物上传步骤。

<a id="saved-sel-reference"></a>

### Standard saved SEL rows without an interface / 无接口的标准 SEL 文件对照

The full upstream CLI can open and probe an interface before command dispatch,
even for a file command. This check does **not** run that entry point. It
links a local adapter from the pinned static archives and calls only the
`ipmi_sel_main` `readraw` branch, in no-controller mode. Interface open
and request callbacks fail the run if ever called; `ereadraw`, which can
consult an SDR, is not used. It runs the normal native MoonIPMI CLI from an
[exact retained receipt](READ_ONLY_VERIFICATION.md).

上游完整 CLI 即使处理文件，也可能在分派前打开接口并探测。本对照不运行该入口，仅从固定归档
链接适配器，调用无控制器模式下的 `ipmi_sel_main/readraw`。若调用接口打开或请求回调立即失败，
也不运行可能查 SDR 的 `ereadraw`。MoonIPMI 侧运行由精确提交凭证保留的正常原生程序。

```sh
commit="$(git rev-parse HEAD)"
python3 examples/power_supply_replacement/check_offline.py \
  --expect-commit "$commit" --keep-evidence "_build/offline-$commit"
python3 tools/saved_sel_reference_check.py \
  --expect-commit "$commit" --evidence-dir "_build/offline-$commit" \
  --reference-profile _build/ipmitool-reference/profile.json \
  --output "_build/saved-sel-reference-$commit.json"
```

Build the reference profile with the current recipe first. The report binds
the used adapter and MoonIPMI executable hashes and stores the separate
outputs. Six nonempty synthetic files compare record ID, UTC timestamp,
sensor type name, sensor number, presence label and assertion direction for 12 rows, including
a repeated row and a deassertion. On an empty file both exit zero without
stdout; only MoonIPMI writes `SEL capture is empty` to stderr. These are
semantic projections, not identical formatting, upstream CLI startup
validation, malformed-file or OEM coverage, or device interoperability.

先用当前配方构建固定 profile。报告记录两边实际程序的哈希，保留各自输出。六份非空合成文件
逐条核对 12 行的记录号、UTC 时间、传感器类型名称、传感器编号、在位标签和断言方向，包含重复与解除断言。
空文件两边均零退出且 stdout 为空，只有 MoonIPMI 向 stderr 提示 `SEL capture is empty`。
这是字段映射对照，不代表格式字节一致、上游完整 CLI 启动、坏文件/OEM 或设备互操作已经验证。

<a id="saved-fru-reference"></a>

### Complete synthetic FRU images / 完整合成 FRU 镜像

Using the same retained evidence and pinned profile, compare the original
and replacement image bytes:

用同一份保留凭证和固定 profile 核对原件与更换件的完整镜像字节：

```sh
python3 tools/saved_fru_reference_check.py \
  --expect-commit "$commit" --evidence-dir "_build/offline-$commit" \
  --reference-profile _build/ipmitool-reference/profile.json \
  --output "_build/saved-fru-reference-$commit.json"
```

The adapter dispatches only the pinned `fru read` handler with in-memory
Area Info and Read FRU Data replies. The reference can write only the newly
chosen test file in the runner's temporary directory; it is never run with
a real transport. Each complete byte-access image is validated by MoonIPMI
first and then compared byte for byte, regardless of the tools' chunk sizes.
If Area Info returns `0xcb`, neither produces an image. The reference handler
returns zero silently, while `fru reassemble ... raw` reports completion
203 and exits one with no output bytes. The check does not exercise partial
or interrupted reads, word access on the reference, upstream CLI startup,
or any FRU write.

适配器只运行固定的 `fru read` 处理函数，Area Info 和 Read FRU Data 均从内存返回。
参考实现只向运行器新建的临时测试路径写文件，不用真实传输。每份完整 byte-access 镜像
先由 MoonIPMI 验证，再逐字节核对，不要求各自分段速度或大小一致。
Area Info 返回 `0xcb` 时两边都没有镜像；参考安静地零退出，MoonIPMI 在 stderr
报告完成码 203、退出 1 且没有字节输出。未运行半截、读中断、参考端 word access、
上游完整 CLI 启动或任何 FRU 写入。

<a id="saved-sdr-reference"></a>

### Complete synthetic SDR repository / 完整合成 SDR 仓库

```sh
python3 tools/saved_sdr_reference_check.py \
  --expect-commit "$commit" --evidence-dir "_build/offline-$commit" \
  --reference-profile _build/ipmitool-reference/profile.json \
  --output "_build/saved-sdr-reference-$commit.json"
```

This calls the pinned `sdr dump` handler through an in-memory adapter.
Only Device ID, repository info, a simulated reservation and known Get
SDR reads are permitted. No sensor is read and no real repository is
accessed or reserved. The resulting temporary file exactly matches three
ordered records (105 bytes) obtained with the normal
`sdr reassemble-repository-record ... raw` entry point. The normal
`sdr readraw` also consumes the reference file in order. Both FRU locator
records survive with the same local FRU ID; this says nothing about real
presence or identity. No malformed repository, Device SDR or upstream
CLI startup is tested.

仅在进程内调用固定的 `sdr dump` 处理函数，允许设备标识、仓库信息、模拟预留及已知 SDR
读取。不读传感器、不访问或预留真实仓库。临时输出与正常的
`sdr reassemble-repository-record ... raw` 逐条重组的三条 105 字节记录完全相同；
正常 `sdr readraw` 也按原顺序读取参考文件。两个定位记录仍指向同一 FRU ID，
不推断真机在位或身份。不含异常仓库、Device SDR 或上游完整 CLI 启动测试。

## Leaf inventory and comparison scope / 叶项与对照范围

Build and run the checks separately on each target platform. Compare the
source archive and synthetic registry with the inputs below. Use the
`binary_sha256` in that build's `profile.json` to identify its executable.
The current offline CI does not build the reference.

每个目标平台都需单独构建并运行对照。源码归档和合成厂商表可与下表核对，
实际程序以该次构建的 `profile.json` 中的 `binary_sha256` 标识。
当前离线 CI 不构建参考程序。

| Reference input / 参考输入 | SHA-256 |
|---|---|
| Unpatched Git archive / 无补丁源码归档 | `17dd44f0fb6c4017b5446a3fd33fc2407842eeedb4300ea065032556f1f1d03b` |
| Synthetic registry / 合成厂商表 | `df7ba33bbda02e24d0eb0fb7e750c35c832944caf0ea4c68a875eee2e42694cb` |

| Stable leaf IDs / 稳定叶 ID | Check / 检查内容 | Limit / 限制 |
|---|---|---|
| `C01.dispatch-help` … `C38.dispatch-help` | 37 reference dispatches, `C30` blocked by disabled readline / 37 项参考分派，禁用 readline 时 `C30` 受阻 | Reference-only `help` dispatch, with distinct echo/exec/set/TSOL semantics / 仅检查参考端的 `help` 分派，echo/exec/set/TSOL 语义各异 |
| `C39.help`, `O01.help/version/invalid-option`, `O02.invalid-interface`, `D03.help/version` | 7 pre-session branches / 7 项会话前分支 | Record stdout, stderr and exit status only / 仅记录输出和退出码 |
| `Oxx.missing-<flag>` | All 26 argument-taking global options reject missing arguments / 26 个必需参数选项的缺参路径 | No valid-value/default/boundary completeness claim / 未覆盖合法值、默认和完整边界 |
| `C05.status.chassis-{basic,faults,buttons,reserved-policy}` | Compare all printed status fields for four fixtures / 核对四种机箱状态的全部打印字段 | CLI formatting and wire sequence excluded / 不比较 CLI 格式或报文序列 |
| `C05.capabilities.raw` | Compare six capability bytes / 对照六字节能力数据 | One reference raw query / 仅该 raw 查询 |
| `C05.restart-cause.0` … `.11` | Compare 12 descriptions / 对照 12 个重启原因描述 | Reserved values remain raw/None, channel checked against fixture / 保留值不解释，通道与合成数据核对 |
| `C12.print.byte`, `.word` | Compare all labels and values for both access modes / 对照两种访问方式下的全部标签和值 | Basic ASCII only, excluding whitespace, files, other encodings, multirecord data and CLI parity / 仅基础 ASCII，不含空白、文件、其他编码、多记录区和 CLI 一致性 |
| `C14.info.basic`, `.version-2` | Compare all printed fields for two version encodings / 对照两种版本编码的全部打印字段 | Fixed UTC and capability flags / 固定时间和能力组合 |
| `C14.get.raw.1`, `.3`, `.5` | Compare three complete raw records / 对照三条完整原始记录 | Check `sel list` stdout on the reference only, excluding MoonIPMI formatting and OEM interpretation / 仅断言参考列表输出，不比较 MoonIPMI 格式或 OEM 解释 |

`reference_cases.py` defines 71 reference-only leaves, including one blocked by this build profile. In the default `diagnostics_check.py` report, `comparisons` contains 24 differential projections. The 62 executions in `results` include MoonIPMI-only short reads, an empty repository and 13 rejection or deadline cases. Neither report exhausts nested commands, parameter tables, privileges, build variants, error paths or G0–G7.

`reference_cases.py` 定义 71 个仅参考端的叶项，其中一项受此构建配置限制。默认 `diagnostics_check.py` 报告的 `comparisons` 包含 24 项差分映射。`results` 的 62 次执行还包括仅 MoonIPMI 的短读、空仓库及 13 项拒绝或时限场景。两份报告均未穷尽嵌套命令、参数表、权限、构建变体、错误路径或 G0–G7。

Run the [loopback example](DEMO.md), [client and response-policy comparisons](COMPARISON.md) and [SDR checks](SDR.md) separately. Their counts cannot be added into a coverage percentage. The response-policy comparison documents differences in responder, NetFn, LUN and checksum handling.

[回环示例](DEMO.md)、[客户端与报文策略对照](COMPARISON.md)和 [SDR 检查](SDR.md)各自独立，不能将用例数相加计算覆盖率。报文策略对照列出响应者、NetFn、LUN 和校验和处理上的差异。

## Corrections and decisions / 修正与待决定项

Restart descriptions 1 and 4 exactly match the known reference strings (`chassis power control command`, `watchdog expired`). SEL info initially added both recognized version bytes `0x51` and `0x02`; the [field checker](DIAGNOSTICS.md) also corrects unknown-version rejection and preserves every version byte in the complete layout. These read-only corrections do not change authentication or packet validation.

已修正两个已知重启原因字符串，并先接受参考已识别的两种 SEL 版本编码；[字段检查器](DIAGNOSTICS.md)进一步修正未知版本拒绝，在完整布局中保留所有版本字节。均为只读修正，不改变认证或报文校验。

For K01–K03, the recommendation for review is to keep suite 17, explicit User privilege and strict authenticated-packet checks as the library defaults. If a reference-compatible mode is required, design it explicitly with synthetic downgrade/default-privilege tests first; do not introduce silent fallback or relax validation now. Keeping the defaults necessarily retains observable differences and cannot satisfy an unqualified “no differences” claim. In particular, accepting a bad IPMI checksum solely because the outer HMAC is valid should remain a recorded divergence unless a concrete compatibility policy is approved.

K01–K03 建议供审核：库默认继续保持套件 17、明确 User 权限和严格的认证后报文校验；如需参考兼容模式，先单独设计，并在合成环境验证降级及默认权限行为，目前不引入静默回退或放宽校验。保留这些默认必然有可观察差异，不能宣称无差异。尤其“外层 HMAC 正确即接受错误 IPMI 校验和”建议继续标记差异，等待具体兼容策略决定。

P1 still needs additional build/data profiles and nested leaf expansion. P2 security/privilege/retry policy decisions, complete CLI/API work, vendor/platform fixtures and eventually separately authorized hardware evidence remain open. The [full matrix](IPMITOOL_PARITY_MATRIX.en.md) keeps all missing/different families in scope; [中文矩阵](IPMITOOL_PARITY_MATRIX.md) retains the same states. Mooncakes publication remains a manual maintainer action.

P1 尚需其他构建/数据 profile 及更深叶项展开；P2 的安全、权限、重试策略、完整 CLI/API、厂商/平台模拟器及以后另行授权的硬件证据均未完成。中英矩阵保留所有缺失/差异，Mooncakes 仍由维护者手动发布。
