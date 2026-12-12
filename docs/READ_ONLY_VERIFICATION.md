# Read-only verification map / 只读功能复现索引

This is an evidence index, not a declaration of IPMI conformance, hardware
support, publication or a release plan. A result only applies to the source
revision, platform and fixture that produced it. Command names below are
MoonIPMI entry points; they are not all names used by other clients.

本页只索引可复跑的当前只读行为，不改变项目计划，不宣称完整符合性、实机兼容或已经发布。
结果只适用于实际测试的提交、平台和夹具。

## Start with one command / 一键入口

From a clean checkout with a native MoonBit toolchain, cached dependencies,
Python 3, a C compiler, `pkg-config` and OpenSSL 3 development files:

```sh
python3 examples/power_supply_replacement/check_offline.py --expect-commit "$(git rev-parse HEAD)"
```

It builds a temporary SDK archive, reports its SHA-256, tests it from an
independent consumer, and builds the normal native CLI. The SDK reader
requires byte-matching checkout files, the package license and notices,
and rejects a ZIP containing local evidence or reference adapters. This
membership check is not a full disclosure or license review. The three consumer
cases separate an empty slot from an occupied slot with unreadable FRU,
retain local aliases while comparing changed serial and asset values, and
keep independent earlier and later capture identities separate. The CLI
also reads the saved files, checks byte-level comparisons, and runs
[`fru inspect-slot`](../examples/power_supply_replacement/README.md#inspect-one-slot)
on all four snapshots in text and JSON, plus missing and mismatched inputs.
The corresponding SEL JSON replays are separate and preserve each row's
original bytes and order.
The three JSON comparisons check SDR and SEL byte differences and FRU
product fields separately, without deriving a combined identity.
There is no hardware endpoint; a successful run is not a registry
publication or a real replacement test.

此入口严格校验所选清洁提交，临时打包 SDK，再用独立消费者和正常原生 CLI 验证合成历史捕获。
独立消费者核对包内文件与检出一致，要求许可和声明文件，不接收本地证据或参考适配器；不等同完整披露/许可审查。
三项分别覆盖空位与不可读、同本地 ID/别名而资产变更，以及旧新快照不倒填身份。
正常 CLI 用 `fru inspect-slot` 的文本和 JSON 两种格式复查四期保存数据，并检查缺失或不匹配输入。
SEL 单独复放 JSON，保留每条原始字节和顺序。
三个 JSON 对照分别检查 SDR、SEL 的字节差异和 FRU 产品字段，不推导共同身份。

To also replay the six standalone saved FRU (including input and voltage),
SDR, SEL and host-reply suites, add `--capture-regressions`. They use the same
native binary without rebuilding it. These are additional offline checks, not
new required inventory workflows or tests of a live host.

加 `--capture-regressions` 可共用同一原生二进制多跑六个保存文件检查，包括 FRU 输入/电压、SDR、SEL
和主机响应。不增加三项清单验收范围，不开设备或主机接口。

Run offline builds and fixed reference checks with Python assertions enabled.
Remove `-O` and `-OO` and unset `PYTHONOPTIMIZE`. Otherwise these entry points
stop before building or certifying a comparison.

离线构建和固定参考对照依赖 Python 断言。请移除 `-O`、`-OO` 并取消 `PYTHONOPTIMIZE`，
否则这些入口会在构建或确认对照结果之前停止。

For a machine-readable receipt, add `--json-receipt`. Build and check
progress goes to stderr. A successful run writes one JSON object to stdout
with the exact clean commit (or an explicit working-files/exported label),
OS/architecture, the invoked Moon executable's reported version and revision
when recognized, the compiler version reported by that toolchain (including
prerelease and build metadata), Python and the declared async dependency, temporary
SDK/native CLI SHA-256 hashes and passed step IDs.
The independent SDK consumer also contributes three verdicts under
`inventory_scenarios`: `empty_slot_vs_present_unreadable`,
`one_local_fru_with_changed_identity`, and `no_backfill_for_earlier_sel`.
Older receipts without `toolchain.moonc`, or an unrecognized compiler reported
as `null`, cannot establish the compiler version. Failures write no success receipt.
For a specific snapshot, use the full
commit with `--expect-commit`; a wrong or dirty checkout is rejected
before building. The receipt contains no package binary, path or fixture
data, and a local pass does not establish hosted CI or hardware behavior.

加 `--json-receipt` 可把进度放在 stderr，成功时只在 stdout 输出一份 JSON，记录检出状态、平台、
分别记录构建工具 moon 和编译器 moonc 的版本、Python 及声明的 async 版本、SDK 与原生 CLI 哈希和成功步骤。
旧凭证无 `toolchain.moonc`，或无法识别编译器而记录为 `null` 时，均不能据此确认编译器版本。
`inventory_scenarios` 逐项记录独立 SDK 消费者验证的三个场景。
指定正式代码快照应同时传完整 `--expect-commit`；错提交或非
洁净时不会构建，也没有成功凭证。凭证不包含二进制、路径或夹具内容，不代表托管 CI 或实机通过。

To keep the exact checked files, add `--keep-evidence NEW_DIR` with
`--expect-commit`. Use a new directory with an existing parent, outside
the checkout or under its ignored `_build`:

```sh
mkdir -p _build
commit="$(git rev-parse HEAD)"
python3 examples/power_supply_replacement/check_offline.py \
  --expect-commit "$commit" --capture-regressions \
  --keep-evidence "_build/offline-$commit"
```

The directory contains only the SDK ZIP, native executable and `receipt.json`.
The script rechecks both retained hashes before writing the file receipt
and never replaces a result directory or uploads it. The native executable
is bound to the platform in the receipt. This option is not a publication step.

同时指定 `--expect-commit` 与 `--keep-evidence NEW_DIR`，可在仓库外或忽略的
`_build` 下留存本次核对的 SDK ZIP、原生程序及 `receipt.json`。
写凭证前复核两份保留文件的哈希；不覆盖已有目录、不上传，原生程序仅对应凭证所列平台。

To check a copied result directory's two files against its receipt without
MoonBit, native dependencies or a runnable executable for this host:

不安装 MoonBit、不运行任何被检查的文件，也可用 Python 核对复制目录的两份文件：

```sh
python3 examples/power_supply_replacement/check_offline.py \
  --verify-evidence path/to/retained-result --expect-commit FULL_COMMIT_FROM_A_TRUSTED_SOURCE
```

This verifies file hashes and the receipt's expected commit; it does not
replay tests, verify the receipt author's identity or authenticate the bundle.
Use the original exact-build command for new verification.
此操作只核对哈希和预期提交，不重跑测试，也不认证提供方或凭证来源。

To rebuild the source ZIP from a plain Git export, use the same toolchain
and cached dependency version. Preserve the exported file modes so the ZIP
can match the one built from an ordinary checkout:

从无 Git 元数据的源码导出重新打包时，使用相同工具链及缓存依赖，并保留导出的文件权限：

```sh
commit="$(git rev-parse HEAD)"
scratch="$(mktemp -d)"
git -c tar.umask=0022 archive "$commit" | tar -xpf - -C "$scratch"
mkdir -p "$scratch/.mooncakes/moonbitlang"
cp -R .mooncakes/moonbitlang/async "$scratch/.mooncakes/moonbitlang/"
(cd "$scratch" && moon package --frozen)
shasum -a 256 "$scratch"/_build/publish/pangbit-moonipmi-*.zip
```

The inline Git setting affects that export only. At the tested Mac setup,
Git's default tar mode made files group-writable; Moon copied those mode
bits into the ZIP even though all file bytes were unchanged. The export
above reproduced the original ZIP byte for byte. Other environments
still require their own verification.

这里的 Git 参数只影响本次导出。实测 Mac 中，默认 tar 导出给文件增加组写权限，
Moon 将其保留到 ZIP，导致文件内容相同但 ZIP 哈希不同。上面的方式可复现实测 ZIP 的完整字节；
其他环境仍需独立核对。

## Targeted checks / 单项复现

Build once when a check takes a CLI path:

```sh
moon build cmd/moonipmi --target native --deny-warn --frozen
CLI=_build/native/debug/build/cmd/moonipmi/moonipmi.exe
```

The table cites [IPMI v2.0 rev. 1.1 E7](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf)
and the [FRU Information Storage Definition rev. 1.3](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-platform-mgt-fru-info-storage-def-v1-0-rev-1-3-spec-update.pdf).
Section references identify the layouts exercised, not every requirement in the section.

| Surface | Reproducible check | What it does not establish |
|---|---|---|
| Saved FRU inventory and read-pair reassembly, language-specific text, ratings, system GUID and compatibility declarations (IPMI §§34.1–2; FRU §§7, 10–18) | `python3 tools/fru_file_check.py "$CLI"` | No verified origin, asset identity inferred from GUID or vendor codes, or equipment-fit decision. |
| Saved FRU input ratings and DC rail voltage declarations (FRU §18) | `python3 tools/fru_power_input_check.py "$CLI"`, `python3 tools/fru_rail_voltage_check.py "$CLI"` | Recorded ratings, not measurements or electrical compatibility. |
| Saved SDR records and names, associations, event-only and locator metadata (IPMI §§43.1–12, 43.15) | `python3 tools/sdr_file_check.py "$CLI"` and the one-command check | No channel/routing verification, inferred live reading, arbitrary OEM decoding or shared-record expansion. |
| Saved SDR declarations, distinct repository/Device fragment reassembly, and saved local threshold, event-status and reading replies with exact-sample factors (§§33.12, 35.3, 35.5, 35.9, 35.13–14, 43.1) | `python3 tools/sdr_file_check.py "$CLI"` | No claim of current thresholds, device provenance, event re-arm or a live measurement. |
| Saved SEL records, whole-entry exchanges and standard event descriptions (§§29.7, 31.5, 32, 42) | `python3 tools/sel_readraw_check.py "$CLI"` | No controller/asset joins, verified source, current state or clock alignment. |
| Saved host capabilities, flags and events (§§22.4, 22.8–10), SPMI and SMBIOS Type 38 declarations, KCS/SMIC/BT readbacks, Device ID and self-test pairs, and SSIF multipart read reassembly (§§9–12, 20.1, 20.4, 33.12) | `python3 tools/host_capabilities_file_check.py "$CLI"` | No current resource resolution, verified origin or health, driver, hardware transport or consuming buffer read. |
| Local FRU area information and one opt-in busy restart (§§34.1–2) | `python3 tools/fru_reserved_check.py` and `python3 tools/fru_busy_check.py` | Uses an in-memory peer. Can discard an interrupted read, but cannot make an actual inventory an atomic snapshot. |
| Smaller Read FRU Data requests after `CAh` (§34.2 and Table 5-2) | `python3 tools/fru_chunk_check.py --reference-profile <profile.json>` | In-memory byte/word fixtures verify the completed inventory and requested offsets. The fixed reference uses different size steps. |
| Device SDR count/header and bounded record reads (§§33.17, 35.2–3) | `python3 tools/device_sdr_info_check.py`, `python3 tools/device_sdr_record_check.py`, `python3 tools/sdr_repository_header_check.py` | Only the individual queries those scripts assert; not arbitrary Device SDR operations. |
| Local sensor readings and explicit threshold/factor sources (§§35.5, 35.9, 35.14, 36.2–3) | `python3 tools/sensor_get_check.py`, `python3 tools/sensor_dynamic_check.py`, `python3 tools/sensor_dynamic_thresholds_check.py` | Existing local scope only. No OEM conversion, threshold write or evidence of current readings on a physical sensor. |
| Controller ACPI/chassis settings and reported channel payload capability/version (§§20.7, 24.8–9, 28.1) | `python3 tools/mc_acpi_check.py`, `python3 tools/chassis_capabilities_check.py`, `python3 tools/channel_payload_support_check.py`, `python3 tools/channel_payload_version_check.py` | No physical power measurement, channel activation or permission inference. |
| Distinct reported Device GUID and System GUID reads (§§20.8, 22.14) | `python3 tools/controller_guid_check.py` | No link from either GUID to an installed asset or independently verified controller. |
| SOL reported payload status and selected configuration (§§24.4, 26.3) | `python3 tools/sol_payload_status_check.py`, `python3 tools/sol_config_check.py` | No ownership/identity, activation or serial stream; no measured bit rate. |
| Selected IPv6 router policy, address slots, advertised prefix and hop limit (Table 23-4) | `python3 tools/lan6_router_check.py` | Configuration reads only; no router discovery, routing, reachability or connection to another address. |
| Event Receiver and auxiliary log metadata (§§29.2, 31.12) | `python3 tools/sel_receiver_check.py` and `python3 tools/sel_auxiliary_check.py` | No event send, route following, modifying log or consuming entries. |

The in-memory checks exercise production command dispatch and formatting after
substituting the transport. They do not prove real BMC behavior, authenticated
interop, platform-specific driver support, or the presence of optional
features. Package and test results do not carry forward automatically to a
different commit or platform. For offline file reads, use completed files;
change detection is not an atomic filesystem snapshot.

内存检查验证命令分派、请求序列及渲染，不证明真机、实际认证互操作、平台驱动或可选功能存在。
不同提交与平台须分别复跑，离线文件也应在写完后再读取。
