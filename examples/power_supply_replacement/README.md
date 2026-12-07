# Power supply replacement / 电源更换

Replay one synthetic controller, one power supply bay and three snapshots taken before removal, with the bay empty, and after installation. A fourth case repeats the original snapshot with a failed FRU read. Run from a source checkout with Python 3, the project's native toolchain and its MoonBit dependencies already available.

在已经具备项目原生工具链和依赖的源码目录运行以下命令。它在临时目录构建原生 CLI，把连接和传输替换为进程内的合成响应，运行实际的参数分派、SDK 读取和文本输出。无需设备地址、口令或监听服务。

```sh
python3 examples/power_supply_replacement/replay.py
```

The source ZIP includes the replay and recorded results. The optional comparison
adapter and its build script are available in the Git checkout. Use that
checkout for the `--reference-profile` command below.

源码 ZIP 包含回放和预期结果。使用下方的 `--reference-profile` 选项时，请从含对照适配器和构建脚本的 Git 源码检出运行。

The replay prints `sdr elist all` and `fru print` for each case. It checks the SDK's outgoing requests and compares both commands' stdout, stderr and exit status with the recorded ipmitool 1.8.19 results. To repeat the comparison against the command handlers from an existing pinned reference build, pass its profile.

默认回放对照随例保存的参考输出。如果本地已有固定参考构建，可在同一次回放中用同一份合成数据运行参考实现。将下例中的路径换成已有的 profile 文件。[Reference build](../../docs/IPMITOOL_REFERENCE.md)

```sh
python3 examples/power_supply_replacement/replay.py --reference-profile path/to/profile.json
```

| Snapshot / 快照 | Entity Presence, sensor `31h` | Product Serial | Product Asset Tag | `fru print` exit |
|---|---|---|---|---:|
| Original / 原件 | Present | SN-010 | AT-ORIGINAL | 0 |
| Empty bay / 空槽 | Absent | — | — | 1 |
| Replacement / 更换件 | Present | SN-020 | AT-NEW | 0 |
| Original, FRU unreadable / 原件在位、库存读取失败 | Present | — | — | 1 |

**How to identify the part.** In all snapshots, SDR entity `10.1` identifies the bay. Both locator names, `PSU inventory` and `PSU slot alias`, refer to logical FRU `0Ah` (decimal 10) on this controller. Each name produces a FRU section. Count those sections as one part within the snapshot. The same local ID is reused after replacement. The changed serial number and asset tag identify the new part in this fixture.

**如何区分空槽和读取失败。** 两种情况下，`fru print` 都会为两个名称输出相同的 `Device not present` 诊断。同一快照中，`PSU 1 presence` 对空槽明确报告 `Absent`，读取失败的原件仍报告 `Present`。定位记录中的 `ns` 是元数据状态。两个定位名在同一控制器、同一快照中指向本地 FRU 10，只计一个部件。更换后这个 ID 会复用。跨快照核对时，使用实体、在位状态和实际读到的序列号及标签。

An inventory read failure leaves the serial and tag unknown. The empty bay is confirmed by its explicit `Absent` sensor event. Every `sdr elist all` exits 0. The two expected `fru print` exits of 1 are successful checks for the replay itself. Both clients use the same fixture bytes, with their own SDR and FRU read sizes and ordering.

## Replay saved SEL, SDR and FRU snapshots / 回放保存的 SEL、SDR 和 FRU 快照

Run both the independent SDK consumer and the normal native CLI in one step
from a checkout with its build dependencies installed:

```sh
python3 examples/power_supply_replacement/check_offline.py --expect-commit "$(git rev-parse HEAD)"
```

The optional argument requires a clean checkout at that exact Git commit;
omit it for local experiments. The script reports the generated ZIP digest,
uses temporary build targets and local synthetic captures, and never connects
to a device or publishes an archive. The separate commands below are useful
when you want to keep the built files. Add `--json-receipt` for one success
object on stdout, with a separate verdict for each of the three workflows
and progress on stderr.

Add `--capture-regressions` to reuse that CLI binary for the standalone saved
FRU, SDR, SEL and host-reply regression suites. The three inventory workflows
above are the same with or without this option.

已安装本地构建依赖时，可用这一条命令复跑独立 SDK 应用和正常 CLI。可选参数要求
开始和结束均为该精确干净提交；普通本地实验可省略。脚本输出本次 ZIP 摘要，
只用临时目录和本地合成文件，不发布或连接设备。要保留产物，使用下面分步命令。
加 `--json-receipt` 时，成功后 stdout 仅输出一份包含三个场景各自结果的 JSON。
加 `--capture-regressions` 可用同一 CLI 二进制执行 FRU、SDR、SEL 和主机响应的文件回归；三项清单流程不变。

The saved replay uses only the synthetic fixtures in this checkout. With MoonBit
native, OpenSSL development files and the project's dependencies already
installed, build a new SDK ZIP and import it into an independent native app:

```sh
moon package --frozen
python3 examples/power_supply_replacement/replay_saved_inventory.py _build/publish/pangbit-moonipmi-0.2.0.zip
```

Use the ZIP produced by your checkout if its version differs. The script
checks the ZIP members against that checkout, builds in a temporary directory,
and reads independent snapshot directories. No BMC, credentials or listener
is required.

原生示例将仓库内的合成数据还原为各期独立快照，从新打的 SDK ZIP 构建仓外应用。
它用 SDR 在位状态区分空槽和 FRU 不可读，按同一控制器及 FRU ID 合并别名，用序列号和
资产标签核对换件。SEL 事件和同期身份信息供人工对照；旧快照缺 FRU 时身份保持未知，
不会以更换后身份倒推旧事件，也不会自动关联事件与部件。

The SDK example's inventory row keeps the sensor's `presence_completion_code`
separate from the FRU's `completion`. Only an explicit sensor reading supplies
`presence`. A saved Get Sensor Reading completion of `0xcb` for the selected
Entity Presence sensor (type `0x25`) supplies `presence_assumption: "Absent"`.
A busy response or an unavailable reading supplies no assumption. The reader
requires a saved sensor request and reply. Missing or empty files produce an
input error before that snapshot yields a row. [IPMI v2.0 E7 §40.2](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=524).

SDK 示例的库存行分别保留传感器的 `presence_completion_code` 和 FRU 的 `completion`。
只有明确读到在位或缺席时才输出 `presence`。所选 Entity Presence 传感器（类型 `0x25`）
的读取回复为 `0xcb` 时，另列 `presence_assumption: "Absent"`。忙碌回复或读数不可用时
不作推定。传感器请求或回复文件缺失、为空均会报输入错误，该快照不产生库存行。

With a successful Area Info reply and no `fru.bin`, the SDK example emits
`fru_status` as `image_not_supplied` and leaves both product identity fields
null. A failed Area Info reply is `area_info_failed` and retains its completion code.
A valid image is `image_supplied`. Empty or invalid images and file errors
other than absence still fail validation. Each event carries its original
16 bytes as `raw_hex` in the saved order. The event row contains no asset identity.

Area Info 成功但未保存 `fru.bin` 时，SDK 示例将 `fru_status` 标为 `image_not_supplied`，
序列号和资产标签保持 `null`。Area Info 失败时标为 `area_info_failed` 并保留完成码，
有效镜像标为 `image_supplied`。空镜像、无效镜像和文件缺失之外的读入错误仍会报错。
事件按保存顺序输出，每条用 `raw_hex` 保留原始 16 字节，事件行不包含资产身份。

### Verify the inputs to each capture / 校验各期快照的输入

After building the SDK ZIP, add the optional capture check to the same
independent consumer:

```sh
python3 examples/power_supply_replacement/replay_saved_inventory.py \
  _build/publish/pangbit-moonipmi-0.2.0.zip --check-capture-scope
```

Two synthetic controllers reuse the same slot, local FRU ID, SDR and SEL
record IDs, and filenames. Their recorded event times are one second apart.
The caller retains a controller ID, capture ID and file digests when it
collects each set. It checks its own evidence before passing the files from
each capture to the reader. Substituting an SDR, FRU or SEL file can satisfy
the SDK's protocol checks. In the example, the caller's evidence rejects
each substitution, including a FRU image with the same declared size.

`group_local_fru_locators` and `inspect_saved_fru_slot` take caller-selected
inputs from one capture. `decode_sel_capture` reads the independently saved
history. Keep the collector's source record separate from display labels,
record IDs and timestamps. Digests establish agreement with recorded bytes.
An event without contemporaneous FRU evidence keeps its asset identity unknown.

两台合成控制器复用槽位、本地 FRU ID、SDR 和 SEL 记录号及文件名，事件时间仅差一秒。
调用者在采集时记录控制器、批次与各文件摘要，交给 SDK 前按各自批次核对。单独替换 SDR、
FRU 或 SEL 仍可能满足协议字段校验，示例用采集证据拒绝这三种误配，包括长度相同的 FRU 镜像。
SDK 按调用者选择的同期输入解析槽位，SEL 独立读取。摘要用来比对已记录的字节，实际来源由采集
记录提供；缺同期 FRU 的旧事件保留未知身份。

## Inspect the saved binary files with the CLI / 用 CLI 查看已保存的二进制文件

Build the native CLI and point the synthetic replay at that executable:

```sh
moon build cmd/moonipmi --target native --frozen
python3 examples/power_supply_replacement/replay_capture_cli.py \
  _build/native/debug/build/cmd/moonipmi/moonipmi.exe
```

The example prepares separate local files and runs `sdr readraw`, `sel readraw`
and `fru decode` without any BMC session. It also runs `fru inspect-slot` to
show the distinction between an explicit empty slot and an unreadable FRU in
the normal CLI. It checks capture order and bytes,
shows the recorded transitions independently, and reports a missing FRU image
as unknown, not as a previous or replacement part. When two FRU files actually
exist, `fru compare-identity <before-file> <after-file>` compares only their
Product Area serial and asset tag. It does not identify a slot or certify a
replacement. The saved SDK replay above separately checks snapshot-level
presence and alias deduplication.

Use `sel compare-captures <before-file> <after-file>` to compare two saved
logs by exact record bytes. It preserves unmatched duplicates and does not
treat matching record IDs as proof that the rows describe the same event.

这条路径用同一批合成数据生成独立的 SDR、SEL、FRU 文件，再用正常 CLI 离线查看。
保留原始数据和记录顺序；缺少 FRU 镜像时身份仍未知，不自动把事件关联到旧件或新件。
若两份 FRU 镜像都存在，可用 `fru compare-identity <before-file> <after-file>` 逐项对照
产品序列号和资产标签，不据此认定槽位或更换。上面的 SDK 回放另行验证每期的在位状态和别名去重。
两份已保存的日志可用 `sel compare-captures` 按完整字节核对，未匹配的重复项保留，
不把相同记录 ID 视为同一事件。

<a id="inspect-one-slot"></a>

### Inspect one saved slot / 查看一个已保存槽位

To try the four bundled snapshots outside the replay runner, write them to
a new local directory. This Python-only step does not build, fetch, contact
a device, or overwrite an existing directory.

如需在回放程序外单独查看四组自带快照，可先把合成文件写入一个新的本地目录。
这一步只需 Python，不构建、不联网、不覆盖已有目录。

```sh
sample="$(mktemp -d)/fixtures"
python3 examples/power_supply_replacement/replay_saved_inventory.py --write-fixtures "$sample"
for case in empty-slot original-fru-unreadable; do
  capture="$sample/$case"
  moon run cmd/moonipmi --target native --deny-warn --frozen -- fru inspect-slot \
    "$capture/sdr.bin" "$capture/sensor-request.bin" "$capture/sensor-reply.bin" \
    "$capture/fru-request.bin" "$capture/fru-reply.bin"
done
```

Both FRU identities are unknown; the first capture reports `Absent` and the
second reports `Present`. The `original` and `replacement` directories also
have `fru.bin` files for `fru compare-identity`. The SEL file in each directory
is separate; use `sel readraw` to inspect it.

两组的 FRU 身份都未知，但第一组记录了 `Absent`，第二组记录了 `Present`。
`original` 和 `replacement` 的 `fru.bin` 可另用 `fru compare-identity` 核对。
每组 SEL 文件独立，用 `sel readraw` 查看。

If you already have the separate input files for one snapshot, run the normal
CLI directly with those files. Omit the last path when no complete FRU image
was saved. It does not fetch a missing file or consult another snapshot.

如果已有同一期的保存文件，可直接运行正常 CLI。没有保存完整 FRU 镜像时省略最后一个路径。
命令不会补读文件、查询设备，或查看其他快照。

```sh
moon run cmd/moonipmi --target native --frozen -- fru inspect-slot \
  sdr.bin sensor-request.bin sensor-reply.bin fru-request.bin fru-reply.bin fru.bin
```

| Input / 输入 | Exact format / 格式 |
|---|---|
| SDR file / SDR 文件 | Concatenated version-`51h` records, as in `sdr readraw` / 与 `sdr readraw` 相同的连续 `51h` 记录 |
| Sensor request and reply / 在位读取请求及回复 | Same direct logical messages as `sdr decode-reading`: `10 2d <sensor-number>` and `14 2d <completion> [reading-data]` / 使用与 `sdr decode-reading` 一致的逻辑报文 |
| FRU request and reply / FRU 区信息请求及回复 | `28 10 <local-fru-id>` and `2c 10 <completion> [size-lo size-hi access]`; only a successful reply carries the three data bytes / 仅成功回复包含三字节数据 |
| Optional image / 可选镜像 | Complete bytes of the declared size, as in `fru decode` / 与 `fru decode` 相同、大小符合声明的完整镜像 |

These are logical message bytes, not IPMB/RMCP packets or hex text. The sensor
number must select one direct local, unshared Full/Compact presence SDR;
the requested FRU must have direct local locator records for the same
physical entity. Matching aliases keep their order. Multiple matching sensor
records or conflicting physical aliases are errors, not a guess. A failed
reading, missing status, failed FRU query, and successful FRU size declaration
without an image remain distinct. A supplied image is checked for size and
structure; its fields stay separate from presence, even if they disagree.
Neither matching selectors nor a valid decode verifies where or when any file
was captured. The command does not accept SEL, scan devices or identify a
replacement. The SDK operation is `inspect_saved_fru_slot`.

文件保存逻辑报文字节，不是 IPMB/RMCP 外层包或十六进制文本。传感器编号须指向唯一、直连、
非共享的本地 Full/Compact 在位 SDR；FRU 请求须指向同一物理实体的本地定位记录。
别名保持原顺序；重复传感器或互相冲突的物理定位会报错。读取失败、缺状态、FRU 请求失败、
成功声明大小但没镜像都不混为一谈。镜像校验大小及格式，其字段始终与在位状态分开，
即使两者矛盾。匹配或解码成功不证明采集来源或时间，不读 SEL、不识别换件。
SDK 对应入口为 `inspect_saved_fru_slot`。

### Use one slot observation in scripts / 在脚本中读取一个槽位

Put `--json` immediately after `inspect-slot` for a single
`moonipmi.saved-slot/v1` object on stdout. For example, after exporting
the synthetic files above:

在 `inspect-slot` 后紧跟 `--json`，stdout 会输出一个
`moonipmi.saved-slot/v1` 对象。已按上文生成合成文件后，可这样运行：

```sh
CLI=_build/native/debug/build/cmd/moonipmi/moonipmi.exe
capture="$sample/original-fru-unreadable"
"$CLI" fru inspect-slot --json \
  "$capture/sdr.bin" "$capture/sensor-request.bin" "$capture/sensor-reply.bin" \
  "$capture/fru-request.bin" "$capture/fru-reply.bin"
"$CLI" sel readraw --json "$capture/sel.bin"
```

This capture has `presence.status: "present"`, independently of
`fru.status: "area_info_failed"` with completion code `203` and null
product fields. A successful area-size reply without an image is
`image_not_supplied`; a valid image is `image_supplied`, even if
one or both product fields are unreadable and remain null. Only an explicit
`absent` presence status indicates that the recorded sensor reported absence.
Other presence statuses keep the reason, with a decimal mask for conflicting
or unrecognized states. IDs and reply completions are decimal, and aliases
keep their source record IDs, optional decoded names and raw name bytes as
hex. Invalid inputs exit nonzero with no JSON. The output is one snapshot's
observation, not an identity key, event join or verification of origin.
The separate SEL command produces one ordered record list, not new fields
attached to the slot. Do not fill missing historical identity using a later
slot observation.

此例的在位为 `present`，独立的 FRU 结果是 `area_info_failed`，完成码为 `203`，
产品字段为 `null`。成功声明大小但没有镜像为 `image_not_supplied`；具有合法镜像为
`image_supplied`，仍可有不可读的空字段。只有 `absent` 表示保存的传感器明确报告空位。
其他在位状态保留原因，冲突或不可解释时保留十进制掩码。编号与完成码均为十进制，别名保留
来源记录号、可选名称、原始十六进制字节。输入无效时非零退出且不输出 JSON；单期结果不能作为
资产身份键、事件关联或来源证明。
后面的 SEL 命令只产生独立、有序的记录列表，不添加到槽位字段，也不要用后期槽位结果补旧件身份。

### Compare separate captures without joining them / 分开核对捕获，不做跨源关联

Run each comparison separately. The same synthetic dataset shows that
unchanged SDR rows, changed FRU fields and additional recorded events have
different meanings:

按类型分别比较。同一批夹具可以同时看到 SDR 记录不变、FRU 字段变化及新增日志，
这三件事含义不同：

```sh
"$CLI" sdr compare-captures --json "$sample/original/sdr.bin" "$sample/replacement/sdr.bin"
"$CLI" fru compare-identity --json "$sample/original/fru.bin" "$sample/replacement/fru.bin"
"$CLI" sel compare-captures --json \
  "$sample/original-fru-unreadable/sel.bin" "$sample/replacement/sel.bin"
```

SDR and SEL emit `moonipmi.saved-record-diff/v1`. Each exact byte
match pairs one occurrence. The `only_before` and `only_after` arrays
retain the unmatched full bytes and source order, including repeats.
Two readable FRU images produce `moonipmi.saved-fru-identity-diff/v1`
with independent serial and asset-tag statuses `unchanged`, `changed`,
or `not_comparable`. A missing or unreadable product field is null;
omit that comparison if no complete image exists. A malformed input
does not produce a partial JSON object. None of these comparisons asserts
that the files share a controller, one timestamp, an asset or an event.

SDR 和 SEL 结果按完整字节一对一匹配，未匹配数组保留各自原顺序、完整字节和重复项。
两份可读 FRU 镜像才比较序列号与资产标签，且分别判断相同、变化或不可比。
缺失或不可读字段为 `null`；没有完整镜像时跳过这一比较。
格式无效不输出部分 JSON，不据此断言控制器、时间、资产或事件相同。

### Reuse bytes from saved exchanges / 复用保存的交换字节

If the input exists as checked exchange files instead of complete records,
the normal executable can write the validated binary to stdout. Use new
output paths, never a path you are reading. Call the built executable rather
than a build command so only the requested bytes go into the output file.

若手头是请求/回复分段，正常原生程序可核对后将完整二进制写到 stdout。重定向到新路径，
不要覆盖读取中的输入；应直接用编译好的程序，不要将构建输出和捕获字节混在一起。

```sh
CLI=_build/native/debug/build/cmd/moonipmi/moonipmi.exe
"$CLI" sdr reassemble-repository-record one-record.mrs1 raw > saved-record.bin
"$CLI" fru reassemble one-inventory.mfi1 raw > saved-fru.bin
"$CLI" sel decode-entry entry-request.bin entry-reply.bin raw > saved-entry.bin
```

Pass the FRU image to `fru inspect-slot` with the corresponding supplied
snapshot files. `sdr readraw` takes the reassembled record as is, or multiple
independently checked records collected by the caller for a single capture.
`sel readraw` takes the 16-byte record separately. None of these commands
follows a next ID, transforms capture order, or splices different snapshots.

重组的 FRU 镜像可与调用者提供的同期文件一同传给 `fru inspect-slot`。`sdr readraw`
接受单条重组记录或调用者独立核对后放入同期捕获的多条记录。SEL 条目始终用 `sel readraw`
单独读取，不会跟读下一条、改动保存顺序或拼接不同期的快照。
