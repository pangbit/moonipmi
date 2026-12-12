# Management CLI with chassis power controls / 管理命令行与机箱电源控制

The native CLI in this checkout supports remote diagnostics and offline inspection
of saved captures. Run `moonipmi -h` for command syntax. Remote commands require
`-H`, `-U` and `-E`. The `bmc` alias applies to remote `mc` commands.
Offline commands such as `mc compare-firmware`, `sdr readraw`, `sel readraw`
and `fru decode` reject connection options and open no session.

**State-changing commands** include explicit chassis power actions and
`chassis identify`. Use them only with separate authorization.
`chassis power status` and `power status` only read the reported state.
This CLI implements a [subset of ipmitool 1.8.19](IPMITOOL_PARITY_MATRIX.en.md).

当前源码中的原生 CLI 可远程诊断，也可离线查看已保存的文件。用 `moonipmi -h` 查看语法。
远程命令必须提供 `-H`、`-U` 和 `-E`，远程 `mc` 命令也接受 `bmc` 别名。
`mc compare-firmware`、`sdr readraw`、`sel readraw` 及 `fru decode` 等离线命令
拒绝连接选项，也不建立会话。

**机箱电源操作和 `chassis identify` 会改变设备状态**，须另行获得授权。
`chassis power status` 与 `power status` 只读取报告的状态。
命令行仅实现 [ipmitool 1.8.19 的部分功能](IPMITOOL_PARITY_MATRIX.md)。

```sh
moon build cmd/moonipmi --target native --deny-warn --frozen
# Supply IPMITOOL_PASSWORD or IPMI_PASSWORD in the process environment.
_build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  -I lanplus -C 17 -L USER+ -H 127.0.0.1 -p 9623 -U tester -E lan stats get
```

The address/port above is only an example; it does not start a mock BMC. Run the
checker below for a self-contained synthetic demonstration. For actual use, supply
one authorised peer and credentials. `lan stats get` reads the selected peer's
counters without clearing them. The CLI prints all nine unsigned 16-bit counters with the reference's
labels, spaces, order and final newlines. Success exits 0. Errors go to stderr and
exit 1; acquisition failures produce no statistics stdout. A later close failure
can occur after the counters have already been printed, following the existing SDK
close contract; reference cleanup/error equivalence remains unclaimed.

上面地址/端口仅为示例，不会启动模拟 BMC；下面检查器提供独立可运行的合成演示。实际使用时指定
一个已授权对端及其凭据。`lan stats get` 只读该对端的计数器，不清零。九个无符号 16 位计数器按参考的标签、
空格、顺序和末尾换行输出，成功退出 0；错误写 stderr 并退出 1，采集失败时不输出统计。
沿用既有 SDK close 契约，计数器输出后仍可能关闭失败；不宣称清理/错误与参考完全一致。

| Input / 输入 | Implemented behavior / 已实现行为 |
|---|---|
| `lan print` / `lan printconf` | First LAN in 1..13 when omitted, explicit 1..14 otherwise; two selected-channel checks and all 21 reference fields, with reference text and defined completion behavior / 省略时自动发现，显式通道 1..14；两次介质检查及全部 21 项，保留参考文本和已定义完成码行为 |
| `lan6 print <channel> support` | Explicit channel 1..14. One `0c/02 [channel, 0x32, 0, 0]` read reports IPv6-only, dual-stack and IPv6 LAN alerting support / 显式指定 1..14，一次读取返回 IPv6-only、双栈和 IPv6 LAN 告警支持能力 |
| `lan6 print <channel> enables` | Explicit channel 1..14. One `0c/02 [channel, 0x33, 0, 0]` read reports the configured mode as `ipv4`, `ipv6` or `both` / 显式指定 1..14，一次读取显示配置的地址启用模式 `ipv4`、`ipv6` 或 `both` |
| `lan6 print <channel> traffic_class` | Explicit channel 1..14. One `0c/02 [channel, 0x34, 0, 0]` read prints the IPv6 header Traffic Class as a decimal byte / 显式通道 1..14，单次读取并以十进制显示 IPv6 流量类别 |
| `lan6 print <channel> static_hops` | Explicit channel 1..14. One `0c/02 [channel, 0x35, 0, 0]` read prints the configured IPv6 static Hop Limit as a decimal byte / 显式通道 1..14，单次读取并以十进制显示 IPv6 静态跳数限制 |
| `lan6 print <channel> flow_label` | Explicit channel 1..14. One `0c/02 [channel, 0x36, 0, 0]` read displays the three-byte IPv6 header Flow Label in decimal / 显式通道 1..14，单次读取并以十进制显示 IPv6 流标签的三个数据字节 |
| `lan6 print <channel> status` | Explicit channel 1..14. One `0c/02 [channel, 0x37, 0, 0]` read reports static and dynamic IPv6 address limits and DHCPv6/SLAAC support / 显式指定 1..14，一次读取显示静态与动态 IPv6 地址容量上限及 DHCPv6/SLAAC 支持位 |
| `lan6 print <channel> static_addr <index>` | Explicit channel 1..14 and index 0..255. One `0c/02 [channel, 0x38, index, 0]` read reports enablement, IPv6 address/prefix and status / 显式指定通道 1..14、索引 0..255，一次读取显示启用状态、IPv6 地址及前缀和记录状态 |
| `lan6 print <channel> dynamic_addr <index>` | Explicit channel 1..14 and index 0..255. One `0c/02 [channel, 0x3b, index, 0]` read reports address source/type, IPv6 address/prefix and status / 显式指定通道 1..14、索引 0..255，一次读取显示地址来源、IPv6 地址及前缀和记录状态 |
| `lan6 router-policy <channel>` | One read of the configured IPv6 router address source flags, not active routes / 单次读取 IPv6 路由地址来源策略，不验证当前路由 |
| `lan6 router-slots <channel>` | One read of the dynamic router info set capacity without listing or contacting routers / 单次读取动态路由信息槽位容量，不遍历或访问路由器 |
| `lan6 router-prefix-status <channel> <0..254>` | Read one matching set's reported prefix length; raw FFh is unspecified, not 255 bits / 读取指定槽位的前缀长度，FFh 表示未指定 |
| `lan6 router-hop-limit <channel>` | Read the optional reported advertisement hop limit, not a setting or a value tied to a router set / 读取可选广告跳数值，不表示设置或指定槽位 |
| `lan stats get` | First LAN in 1..13, two selected-channel rechecks, then `0c/04 [channel, 00]` / 发现 1..13 中首个 LAN，复查两次，再不清零读取 |
| `lan stats get <channel>` | Explicit 1..14, including 12/13/14; two rechecks and the same read / 显式 1..14（含 12/13/14），复查两次后读取 |
| `lan alert print` | First LAN in 1..13, one recheck, parameter 17, then parameters 18/19 for selectors 0..maximum (at most 16 entries) / 发现 1..13 中首个 LAN，复查一次，读取参数 17，再按 0..最大编号读取 18/19，最多 16 项 |
| `lan alert print <channel> [destination]` | Explicit channel 1..14; destination 0..255 must fit the advertised maximum; omit destination to enumerate / 显式通道 1..14，目的地 0..255 仍须落在声明范围内，省略目的地则枚举 |
| `mc getenables` / `bmc getenables` | One empty-payload `06/2f` read; seven reference enable lines, omitting reserved bit 4 / 一次无参数读取，输出参考七行使能状态，不显示第 4 保留位 |
| `mc acpi get` / `bmc acpi get` | One empty-payload `06/07` read of recorded system and device ACPI settings, not actual power or a setter / 一次无参数读取控制器记录的系统和设备 ACPI，不测量或修改电源 |
| `mc compare-firmware --same-device [--json] <before-reply> <after-reply>` | Compare reported firmware fields from two saved Get Device ID replies / 离线对照两份设备标识回复中的固件修订。 [Example / 示例](MC_INFO_CLI.md#compare-firmware-in-two-saved-reports) |
| `mc info` / `bmc info` | One empty-payload `06/01` read; complete normal Device ID text, selected-source manufacturer bytes and fixed OEM product names / 一次无参数身份读取，完整正常字段、选定来源的制造商名称字节及固定产品名；默认 IANA 数据仍缺 |
| `mc guid [mode]` / `bmc guid [mode]` | System GUID (`06/37`); reference text, automatic or explicit encoding and uint32 timestamp / 系统 GUID，保留参考输出、自动或显式编码和 uint32 时间 |
| `mc controller-guid` / `bmc controller-guid` | One controller Get Device GUID (`06/08`) read; raw bytes only, no fallback / 仅一次管理控制器 GUID 读取，显示原始字节，不回退 |
| `mc getsysinfo <name>` / `bmc getsysinfo <name>` | Six named strings with reference block/text/NUL/padding behavior and positive-completion exit zero / 六项字符串，保留参考分块、文本、NUL、填充及正完成码零退出 |
| `mc watchdog get` / `bmc watchdog get` | One empty-payload `06/25` read; complete watchdog status and one-decimal countdown text / 一次无参数读取，输出完整看门狗状态和一位小数倒计时 |
| `mc selftest` / `bmc selftest` | One empty-payload `06/04` stored-result read; reference text and exit 1 for result codes `56/57/58/ff`, exit 0 otherwise / 无参数读取已有自检结果；结果码 `56/57/58/ff` 退出 1，其余退出 0 |
| `chassis selftest` | The same read with chassis-specific text and exit 0 for every complete valid result / 同一读取采用机箱专用文本，完整合法结果均退出 0 |
| `chassis decode-restart-cause <reply-file>` | Read the reported restart cause and its four-bit code / 离线查看自报重启原因和四位原码。 [Example / 示例](CHASSIS_CLI.md#read-a-saved-restart-cause-or-power-on-counter) |
| `chassis compare-poh [--same-device-in-order] <first-reply> <second-reply>` | Compare two saved POH counts and their counted minutes / 对照两份保存的 POH 计数和计入分钟数。 [Example / 示例](CHASSIS_CLI.md#compare-two-saved-power-on-counters) |
| `chassis decode-poh <reply-file>` | Read the cumulative power-on count, minutes per count and exact product / 离线查看累计通电计数、单位与精确分钟数。 [Example / 示例](CHASSIS_CLI.md#read-a-saved-restart-cause-or-power-on-counter) |
| `chassis decode-status <status-reply> [full]` | Inspect the saved power summary. Add `full` for reported faults, intrusion and optional front-panel fields. / 离线查看电源简报。加 `full` 查看回包报告的故障、入侵和可选面板字段。 [Example / 示例](CHASSIS_CLI.md#inspect-a-saved-chassis-power-report) |
| `chassis status` | One empty-payload `00/01` read; complete status text including optional front-panel controls / 一次无参数读取，输出完整状态文本及可选前面板控制状态 |
| `chassis capabilities` | One empty-payload `00/00` read; shows advertised capabilities and raw address metadata without following it / 一次无参数读取，只显示声明的能力和原始地址元数据，不访问所报告地址 |
| `chassis poh` | Reference single-precision POH text; exact SDK counter retained / 参考单精度通电计数文本，SDK 仍保留精确计数 |
| `chassis identify [interval\|force]` | Changes the identification state via `00/04`. The default interval is 15 seconds. / 通过 `00/04` 改变识别状态，默认时长为 15 秒。 |
| `chassis policy list` | Query supported restore policies using the no-change selector / 仅查询支持的恢复策略，保持原设置 |
| `chassis restart_cause` | Read the recorded restart cause / 读取已记录的重启原因 |
| `chassis bootparam get <0..7> [set-selector]` | Read a boot parameter with an optional set selector / 读取指定启动参数，可选集合选择器 |
| `chassis bootmbox get block <nonnegative-short>` | Read one mailbox block using the low byte of a value in 0..32767 / 取 0..32767 范围内数值的低字节作为邮箱块编号，仅读取该块 |
| `sdr info` | One repository-info read; complete reference fields, free-space sentinels, operation flags and timestamps / 单次仓库信息读取，输出完整参考字段、空间特殊值、操作位和时间 |
| `sdr allocation` | Separate optional allocation info; one additional Get only when advertised, real zero distinct from unspecified / 单独查看分配信息，声明支持才追加一次 Get，区分零与未指定 |
| `sdr time get` | One `0A/28` read of the SDR clock; raw value and time class, no SEL fallback / 单次读取 SDR 仓库时钟，保留原值与时间类别，不回退到 SEL |
| `sdr device-info [sensors\|records]` | One `04/20` read of the addressed device. LUN 0 sensor count by default, or explicit device SDR record count / 单次读取当前设备，默认 LUN 0 传感器数，也可明确选择设备 SDR 记录数 |
| `sdr device-record <first\|1..65534>` | One `04/21` whole-record read. Displays ID, next-ID marker, type, and raw body without following or interpreting it / 从当前设备读取指定的单条完整记录，显示 ID、下一条标记、类型和原始记录体，不跟读、不解释 |
| `sdr dump <new-file>` | Save up to 1024 central repository records in order. An empty repository produces a zero-byte file. / 按顺序保存中央仓库记录，最多 1024 条。空仓库生成零字节文件。 |
| `sdr device-dump <new-file>` | Save up to 255 Device SDRs from the addressed target after checking the count and population metadata. / 核对记录数、LUN 掩码和变更标记后，保存当前目标的 Device SDR，最多 255 条。 |
| `sdr repository-header <first\|last\|1..65534>` | Check central repository version and read one five-byte header; no reservation or record body / 检查中央 SDR 仓库版本，仅取一条五字节记录头，不预留、不读取记录体 |
| `sdr list` | CSV for local Full/Compact sensors in repository order after a validated traversal. Other record types are skipped. / 完整验证遍历后按仓库顺序输出本地 Full/Compact 传感器的 CSV，跳过其他记录 |
| `sdr list all` | Legacy CSV view for a repository containing only Full/Compact sensors / 适用于只含 Full/Compact 传感器仓库的既有 CSV 视图 |
| `sdr list full` / `sdr list compact` | Read only the selected sensor type in repository order and display the reference short table or `-c` CSV / 按仓库顺序仅读取选定类型的传感器并输出参考简表或 `-c` CSV |
| `sdr elist [full\|compact]` | Extended Full/Compact table with sensor number, status, entity and readings or events, or `-c` CSV / 显示编号、状态、实体和读数或事件的 Full/Compact 扩展表，支持 `-c` CSV |
| `sdr elist fru` | Only FRU locator metadata, including duplicate aliases, in repository order / 仅读取 FRU 定位元数据，按仓库顺序保留别名 |
| `sdr elist mcloc` / `sdr elist generic` | List only management controller or generic device locators, without polling sensors / 仅列出管理控制器或通用设备定位记录，不读取传感器 |
| `sdr elist all` | Repository-order text or `-c` CSV for Full, Compact, Event-Only and generic device, FRU and management controller locators. Only Full/Compact sensors are polled. / 按仓库顺序导出三类传感器及通用设备、FRU、管理控制器定位记录的文本或 CSV，仅 Full/Compact 需要读数 |
| `sdr list event` / `sdr elist event` | Event-Only record metadata in short text, extended text or CSV. No reading or threshold queries / 以短表、扩展表或 CSV 显示 Event-Only 元数据，读数和阈值查询均为零 |
| `sdr type [name]` | Lists type names when omitted. A name such as `Fan` selects matching Full, Compact and Event-Only records in repository order, with extended text or `-c` CSV. / 省略名称时显示类型目录。按名称筛选三类记录，按仓库顺序输出扩展文本或 CSV。 |
| `sdr entity <id>[.<instance>]` | Selects one decimal SDR entity or slot before acquiring matching local sensor readings; text or CSV, locator aliases retained / 先按十进制 SDR 实体或槽位筛选，再读匹配的本地传感器；文本或 CSV 保留别名 |
| `sdr get <name>` | Selects the first exact stored name or a unique shared Compact member name. Displays Event-Only or standard local logical FRU locator metadata as text even with `-c`, or reads one local Compact discrete or Full analog threshold sensor with fixed conversion. Tolerance is available for linear records. / 按存储名称取首个完整匹配项，共享 Compact 成员名必须唯一。Event-Only 或标准本地逻辑 FRU 定位符即使用 `-c` 也显示元数据文本。本地 Compact 离散或支持固定换算的 Full 模拟阈值传感器读取一次。线性记录可显示容差。 |
| `sdr hysteresis <name>` | Read raw hysteresis for the first exact name only if it is a local unshared threshold sensor; uses fixed SDR values or one Get command / 读取首个同名的本地非共享阈值传感器，固定值来自 SDR，其余仅在声明可读时发一次 Get |
| `sdr event-enables <name>` | Read event-message/scanning flags and raw optional masks for the selected local sensor; no setter / 只读所选本地传感器的事件发送、测量扫描标志和原始可选掩码，不修改状态 |
| `sdr event-status <name>` | Read present or latched event-status bytes for the selected local sensor; masks are not interpreted when state is unavailable / 只读所选本地传感器的当前或闩锁事件状态，状态不可用时不解释掩码 |
| `sdr sensor-type <name>` | Read controller-reported type codes and compare them against the SDR without replacing either / 读取控制器报告的类型并与 SDR 核对，不覆盖任何一方 |
| `sdr factors <name> <0..255>` | Read device-reported calibration factors for one explicit raw byte, with no actual measurement or table scan / 只读指定原始字节对应的校准系数，不测量传感器或扫描系数表 |
| `sdr dynamic-value <name>` | Explicitly read a local standard 0x70 analog threshold sensor, then apply the factors for its actual raw reading / 显式读取一个本地标准 0x70 模拟阈值传感器，并使用该次原始读数对应的系数 |
| `sdr dynamic-thresholds <name>` | Convert only reported settings of one standard `0x70` sensor using per-byte factors; no measurement or writes / 只用各原始字节的系数换算标准 `0x70` 传感器已报告阈值，不读取实时测量值、不写入 |
| `sdr thresholds <name>` | Show six raw threshold fields from fixed SDR or one read, with absent fields explicit / 按声明来源查看六个原始阈值字段，保留缺失，不设置阈值 |
| `sdr readraw <file>` | Offline 0x51 record framing and stored sensor/FRU locator metadata, text or raw CSV / 离线查看 0x51 记录原始数据及本地传感器/FRU 定位元数据 |
| `sdr decode-bcd-name <record-file>` | Print the BCD Plus identifier from one saved sensor or locator SDR / 显示单条已保存传感器或定位记录的 BCD Plus 标识 |
| `sdr compact-sharing <record-file>` | Show the stored sharing declaration for one Compact SDR / 查看单条 Compact SDR 的共享字段 |
| `sdr decode-calibration <file>` | Inspect Full analog calibration declarations, not a measurement or validation / 离线查看 Full 模拟校准声明，不测量或验证实际精度 |
| `sdr threshold-metadata <file>` | Separate saved Full threshold access, comparison-field and initialization declarations / 离线区分阈值访问、比较字段与初始化声明 |
| `sdr decode-reading <record-file> <request-file> <reply-file> [<factors-request-file> <factors-reply-file>]` | Inspect one saved local reading with an explicit SDR and optionally matching 0x70 factors; not current state or source verification / 离线核对一条读数、显式 SDR 与可选的对应 0x70 因子，不判断实时状态或来源 |
| `sdr decode-thresholds <record-file> <request-file> <reply-file>` | Distinguish the saved reply's readable mask from the record's access declaration / 离线区别回复标示可读项与记录的访问声明 |
| `sdr decode-hysteresis <record-file> [<request-file> <reply-file>]` | Read fixed counts from one SDR or reported counts from a saved exchange / 单份 SDR 可读固定迟滞计数，另附请求和回复可读当时报告的计数。 [Example / 示例](SDR.md#decode-saved-hysteresis) |
| `sdr decode-sensor-type <record-file> <request-file> <reply-file>` | Compare SDR and saved controller sensor and event/reading type codes / 离线对照 SDR 声明和回复中的传感器及事件类型码。[Example / 示例](SDR.md#compare-saved-sensor-types) |
| `sdr decode-event-enables <record-file> <request-file> <reply-file>` | Inspect saved scanning and event-message settings and the two reported enable masks / 离线读取扫描、事件消息开关及两个方向的启用掩码。[Example / 示例](SDR.md#inspect-saved-event-enables) |
| `sdr decode-event-status <record-file> <request-file> <reply-file>` | Inspect saved flags and optional raw masks, distinguishing latched from present-status format / 离线查看标志及实际掩码字节，区分闩锁与当前状态格式 |
| `sdr reassemble-device-record <file>` | Reconstruct one saved Device SDR from consistent request/reply fragments / 从一致的已保存请求和回复分段重组一条 Device SDR |
| `sdr decode-device-info <info-request> <info-reply>` | Inspect one saved Device SDR count, LUN mask and raw change indicator / 离线查看一份设备 SDR 报告的计数口径、LUN 掩码与原始变更标记。 [Example / 示例](SDR.md#inspect-one-saved-device-sdr-info-report) |
| `sdr compare-device-info --same-device-and-lun <before-request> <before-reply> <after-request> <after-reply>` | Compare counts and raw change indicators from two saved direct LUN-0 exchanges / 比较两次保存的计数与原始变动指标。[Example / 示例](SDR.md#compare-saved-device-sdr-info) |
| `sdr compare-device-count --same-device-and-batch <info-request> <info-reply> <file> [<file> ...]` | Compare the reported Device SDR record count with a complete saved MDS1 chain / 对照设备报告的记录数与完整保存链条数。 [Example / 示例](SDR.md#saved-device-sdr-count) |
| `sdr reassemble-device-chain --same-device-and-batch <file> [<file> ...]` | Check saved Device SDR links in acquisition order. The caller declares a common device and batch / 按采集顺序核对保存的 Device SDR 记录链，调用者须声明同一设备、同一批次 |
| `sdr decode-allocation <reply-file>` | Inspect one saved central SDR allocation report / 查看一份已保存的中央 SDR 仓库分配报告。 [Example / 示例](#saved-allocation-reports) |
| `sdr decode-time <time-reply>` | Read the central repository clock from one saved reply / 离线读取一份中央 SDR 仓库时钟回复。 [Example / 示例](SDR.md#inspect-a-saved-central-repository-clock) |
| `sdr decode-repository-info <info-reply>` | Inspect one saved central SDR repository report / 离线显示中央 SDR 仓库报告的计数、空间、溢出标志与时间。[Example / 示例](SDR.md#inspect-one-saved-central-repository-report) |
| `sdr compare-repository-count --same-repository-and-batch <info-reply> <file> [<file> ...]` | Compare a saved §33.9 central repository count with a complete MRS1 chain / 对照中央仓库报告数与完整 MRS1 保存链条数。[Example / 示例](SDR.md#compare-the-central-repository-count-with-a-saved-chain) |
| `sdr reassemble-repository-chain --same-repository-and-batch [--raw] <file> [<file> ...]` | Validate the links across saved central repository reads, then list selectors and IDs or emit the ordered record bytes / 离线核对中心仓库的记录链，列出选择器与记录号或输出原始记录。[Example / 示例](SDR.md#saved-central-sdr-chain) |
| `sdr reassemble-repository-record <file> [raw]` | Reconstruct one saved central repository record without a new reservation or traversal; `raw` writes only the record bytes / 离线重组一条已保存的中心仓库记录，不预留或遍历；`raw` 仅输出记录字节 |
| `sdr compare-captures [--json] <before-file> <after-file>` | Compare exact saved binary records and duplicate counts, not sensor or FRU identities / 离线逐字节核对快照与重复项，不关联传感器或 FRU 身份 |
| `sdr decode-legacy-channel <file>` | Decode one saved version-01h/type-14h channel record, not present configuration or a route / 离线解码一条旧通道声明，不确认当前配置或选路 |
| `host decode-capabilities <kind> <file>` | [Offline host-interface reply decoder](HOST_INTERFACE.md) for SSIF, KCS, SMIC or BT; no driver or network / 离线解码主机接口响应，不打开驱动或网络 |
| `host decode-interface-status <kcs\|smic\|bt> <file>` | Decode one previously saved register byte, without register or device access / 离线查看一个已保存的状态字节，不访问寄存器或设备 |
| `host decode-ssif-sdr <request-file> <read-blocks-file>` | Decode one complete saved repository record from a single-part or multipart Get SDR reply / 从保存的单段或多段 Get SDR 回复解码一条完整仓库记录 |
| `host decode-selftest <request-file> <reply-file>` | Inspect a saved result; exit success confirms decoding, not health / 解码已存自检报告，成功退出不代表设备健康 |
| `host compare-declarations <spmi-file> <smbios-type38-file>` | Compare two stored interface and revision declarations without resolving resources or identity / 离线对照双方声明的接口和版本，不选资源、不判定身份 |
| `host decode-spmi <file>` | Inspect a saved revision-5 ACPI SPMI table without accessing described resources / 查看已保存的 ACPI SPMI 表，不访问表内地址或中断资源 |
| `host decode-smbios-ipmi <file>` | Inspect one saved SMBIOS Type 38 formatted record, not current host resources / 查看一条已保存的 SMBIOS Type 38，不验证当前主机资源 |
| `host decode-device-id <kind> <request-file> <reply-file>` | Validate saved KCS/SMIC/BT or single-part SSIF Get Device ID framing and display its reported result / 核对已保存的 KCS、SMIC、BT 或单段 SSIF 设备标识帧并显示声明 |
| `host decode-message-flags <file>` | Offline standard message flag metadata; does not read or clear queues / 离线解码消息标志，不读取或清除队列 |
| `host decode-event-buffer <file>` | Decode one saved event without inferring an SEL entry from reserved IDs or accessing a queue / 离线解码已存事件，保留占位记录号，不关联仓库或访问队列 |
| `sensor list` | CSV with readings and six threshold columns. Fixed Full threshold sensors use `04/27`. Unavailable settings and dynamic thresholds show `na`. / CSV 输出读数与六个阈值列。固定换算的 Full 阈值传感器通过 `04/27` 读取设定值，不可用的设置和动态阈值显示 `na`。 |
| `sensor reading <id>...` | Case-sensitive named analog readings, one repository traversal and only selected reads; first matching metadata or unsupported route does not redirect to a duplicate / 大小写敏感且仅读取所选项，若首个同名项仅是元数据或路由不支持，不会转读后续同名项 |
| `sensor get <name>` | Text detail for one exact, local Full analog threshold or Compact discrete sensor. Thresholds use only their advertised source / 仅对一个精确名称的本地 Full 模拟阈值或 Compact 离散传感器显示文本详情，阈值严格按声明来源 |
| `fru print` | Local asset inventory with locator names, product serials and asset tags. Reads the advertised built-in FRU first, then local logical FRUs in SDR order. / 本地资产清单，先读设备声明支持的内建 FRU，再按 SDR 顺序列出本地逻辑 FRU 的定位名称、产品序列号和资产标签 |
| `fru print <id>` / `fru list <id>` | Read and validate one local FRU by ID, with byte or word access / 按 ID 读取并校验一个本地 FRU，支持按字节或字访问 |
| `fru read <0..254> <new-file>` | Save one complete validated FRU image, up to 8192 bytes, to a new local file / 将校验通过的完整 FRU 镜像保存至本地新文件，最多 8192 字节 |
| `fru info <id>` | One inventory-area metadata read for ID 0..254; reports bytes and access mode without reading the body or inferring presence / 对一个 0..254 ID 只读区元数据，显示字节数和访问方式，不读库存内容、不推断在位 |
| `fru retry-busy <id>` | Explicit single-ID read with one complete restart after Read FRU Data `81h`; no stale prefix, discovery or writes / 显式单 ID 只读，数据读取返回 `81h` 时最多完整重读一次，不拼接旧前缀、不发现或写入 |
| `fru power <id>` | Advertised PSU capacity, optional peak ratings and hot-swap flag from the local FRU, not live measurement / 从指定本地 FRU 读取标称功率、可选峰值和热插拔标志，不是实时测量 |
| `fru rails <id>` | Nominal voltages, current and ripple ratings for standard/extended DC output and load records, not sensor readings / 指定 FRU 中普通与扩展 DC 输出/负载的标称电压、电流和纹波，不读取实时传感器值 |
| `fru decode <file> internal-use raw` | Extract the recorded Internal Use Area as binary for offline comparisons / 从已保存的 FRU 镜像中提取内部使用区原始字节。[Example / 示例](DIAGNOSTICS.md#extract-the-internal-use-area-from-a-saved-fru-image) |
| `fru decode <file> file-ids` | Display the stored Board and Product FRU File IDs / 离线查看已保存的板卡与产品 FRU 文件 ID |
| `fru decode <file> [inventory\|power\|input\|power-signals\|rails\|rail-voltage\|system-guid\|management-names\|compatibility]` | Decode saved FRU inventory, ratings and declarations without a session or inferred asset identity / 离线解析清单、标称参数和声明，不建立会话或推断资产身份 |
| `fru compare-identity [--json] <before-file> <after-file>` | Compare readable Product Area serial and asset tag in two saved images; unavailable fields are not comparable / 离线对照两份镜像中可读的产品序列号与资产标签，缺失或不可读不算未变 |
| `fru inspect-slot [--json] <sdr-file> <sensor-request> <sensor-reply> <fru-request> <fru-reply> [<fru-image>]` | [Inspect one saved slot](../examples/power_supply_replacement/README.md#inspect-one-slot) as text or JSON, with separate presence and FRU observations; no event or asset attribution / 用文本或 JSON 查看一个槽位的独立在位与清单证据，不关联事件与资产 |
| `fru compare-image-length --same-record-and-capture <info-reply> <image-file>` | Compare the reported byte count with a saved image length / 对照报告的字节数与保存镜像的实际长度。 [Example / 示例](DIAGNOSTICS.md#compare-a-saved-fru-image-length) |
| `fru decode-info <info-reply>` | Show the reported size in bytes and byte/word access mode from one saved reply / 单份离线回复中的字节数与访问模式。 [Example / 示例](DIAGNOSTICS.md#inspect-a-saved-fru-area-info-reply) |
| `fru reassemble <file> [raw]` | Inspect one complete FRU reconstructed from saved read pairs; `raw` writes only the complete image / 离线核对保存的读取分段；`raw` 仅输出完整镜像 |
| `sel` / `sel info` | Complete base information and optional read-only `0a/41` allocation metadata / 完整基础信息及可选只读 `0a/41` 分配信息 |
| `sel list\|elist [<count>\|first <count>\|last <count>]` | Text or CSV in repository order. A count alone selects the first entries if positive and the last if negative. Zero selects all. / 按仓库顺序输出文本或 CSV。单独给出计数时，正数取开头若干条，负数取末尾若干条，零取全部。 |
| `sel writeraw <new-file>` | Save complete 16-byte records to a new file. An empty SEL prints a diagnostic and creates no file. / 将完整的 16 字节记录保存到新文件。空 SEL 输出提示，不创建文件。 |
| `sel get <id>` | One `0a/43` read at the exact nonreserved ID, with raw bytes and decoded fields where available; no asset lookup / 按已知 ID 单条读取原始记录；识别的字段可解释，不关联资产 |
| `sel readraw [--json\|--json-with-source] <file>` | Offline text, raw CSV or JSON. The explicit source view adds recorded generator metadata. / 离线文本、原始 CSV 或 JSON。显式选择来源视图时附加记录中的生成器元数据。 |
| `sel ereadraw [--same-controller-and-batch <sdr-file>] <sel-file>` | Offline text with a unique saved SDR name when the caller declares matching capture context. / 离线文本。调用者声明同一控制器和批次后，显示可唯一对应的保存 SDR 名称。 |
| `sel decode-entry <request-file> <reply-file> [raw]` | Validate one saved whole entry exchange; `raw` writes exactly one 16-byte record / 核对一对已保存整条读取报文；`raw` 仅输出一条 16 字节记录 |
| `sel decode-entry-chain --same-log-and-batch [--raw] <request> <reply> [<request> <reply> ...]` | Check a saved SEL chain and list its links or emit its original rows / 核对保存的 SEL 整条记录链，可输出原始记录。[Example / 示例](DIAGNOSTICS.md#check-a-saved-sel-entry-chain) |
| `sel decode-allocation <reply-file>` | Inspect one saved SEL allocation report / 查看一份已保存的 SEL 分配报告。 [Example / 示例](#saved-allocation-reports) |
| `sel decode-time <time-reply> <utc-offset-reply>` | Inspect the saved clock and declared signed offset / 离线查看 SEL 时钟读数、时间类别及声明偏移。 [Example / 示例](DIAGNOSTICS.md#inspect-a-saved-sel-clock-and-utc-offset) |
| `sel decode-info <info-reply>` | Summarize one saved Get SEL Info reply, including overflow at zero entries / 离线查看单份 SEL 报告的计数、溢出标志、可用空间和时间。 [Example / 示例](DIAGNOSTICS.md#inspect-a-saved-sel-info-reply) |
| `sel compare-entry-count --same-log-and-batch <info-reply> [<request> <reply> ...]` | Compare a saved Get SEL Info count with an entry chain, or show a reported zero alone / 核对 SEL 报告数与完整保存链，单独区分零报告。[Example / 示例](DIAGNOSTICS.md#compare-the-reported-sel-count-with-saved-entries) |
| `sel compare-captures [--json] <before-file> <after-file>` | Compare exact 16-byte rows one-for-one; duplicate counts are kept and IDs alone are not matched / 离线逐条核对完全相同的 16 字节记录，保留重复次数，不仅凭 ID 关联 |
| `sel time get` | One `0a/48` read of the SEL clock with reference timestamp formatting / 单次 `0a/48` 读取事件日志时钟并按参考格式显示 |
| `sel time utc-offset` | One `0A/5C` read of the current configured UTC offset; does not convert SEL history / 单次读取当前 SEL 时钟配置的 UTC 偏移，不转换历史记录 |
| `sel aux-info mca\|oem1\|oem2` | One `0A/5A` auxiliary metadata read; no SEL enumeration, consuming reads or writes / 单次读取辅助日志元数据，不枚举 SEL、不消费日志条目或写入 |
| `sel receiver get` | One `04/01` read of the reported Event Receiver setting; no receiver connection or event send / 单次读取控制器报告的事件接收设置，不连接接收器或发送事件 |
| `user summary [channel]` | One `06/44` read; maximum/enabled/fixed counts in reference text or CSV / 单次 `06/44` 读取，输出最大/启用/固定名字计数的参考文本或 CSV |
| `user list [channel]` | Bounded `FollowMaximum` enumeration with reference table, access flags, privileges and CSV / 有界 `FollowMaximum` 枚举，输出参考表格、访问标志、权限和 CSV |
| `channel authcap <channel> <privilege>` | Complete reference capability text and one completion-only `8e02` to `0e02` fallback / 完整参考认证能力文本和完成码触发的一次 `8e02` 到 `0e02` 回退 |
| `channel getaccess <channel> [id]` | Single-user or bounded `InitialMaximum` detail, not channel-wide policy / 单用户或有界 `InitialMaximum` 详情，不读取通道级策略 |
| `channel info [channel]` | Complete medium/protocol/session/vendor fields plus volatile and nonvolatile settings for LAN media / 完整介质/协议/会话/厂商字段，LAN 介质另读活动与持久策略 |
| `channel payload-support <channel>` | One declared capability read for an explicit standard selector, no payload activation or user access inference / 只读指定通道的负载声明，不激活，也不推断用户权限 |
| `channel payload-version <channel> <ipmi\|sol>` | Read one reported standard payload format version; no session or payload changes / 读取一个标准负载报告的格式版本，不改会话或负载状态 |
| `sol status` | One Get Payload Activation Status read for SOL; capacity and all 16 instance bits, no activation or owner lookup / 仅查 SOL 容量和 16 实例位，不激活或查拥有者 |
| `sol config <channel> <field>` | One selected enable/buffer/retry or nonvolatile/volatile bit-rate read; not activation or measured timing / 单次读取启用、缓冲、重试或两种位速率设置，不激活或测量 |
| `channel getciphers <ipmi\|sol> [channel]` | Bounded pages and reference text/CSV with first-12 display; full SDK results retained / 有界分页与参考文本/CSV，前 12 条显示，SDK 保留完整结果 |
| `session info active` / `session info all` | Current or bounded slot enumeration with valid count/header/LAN/Serial layouts / 当前或有界槽位枚举，支持有效计数/头部/LAN/Serial 布局 |
| `session info id <uint32>` | Full uint32 ID including `0xffffffff` / 完整 uint32 ID，包含 `0xffffffff` |
| `session info handle <uint32>` | Reference low-byte truncation; SDK keeps 0..255 / 按参考截断低 8 位，SDK 仍限制 0..255 |
| `dcmi discover` | Reference capability selectors 1–4 and complete normal text / 按参考读取能力选择器 1–4，输出完整正常文本 |
| `dcmi asset_tag` | Read the asset tag and show raw bytes in hex when needed / 读取资产标签，必要时以十六进制显示原始字节 |
| `dcmi get_mc_id_string` | Read the management controller identifier string / 读取管理控制器标识字符串 |
| `dcmi power reading` | Show the measurement state and power statistics when active / 显示测量状态，启用时输出功率统计 |
| `dcmi power get_limit` | Inspect the power limit state and available settings without changing them / 只读功率限制状态及已报告的设置 |
| `dcmi get_temp_reading` | Signed inlet/CPU/baseboard readings, entity completion diagnostics and reference pagination / 带符号 inlet/CPU/baseboard 读数、实体完成码诊断及参考分页 |
| `chassis power status` / `power status` | The same read and complete-layout decoder; one reference power-state line / 同一读取和完整布局解码器，输出参考单行电源状态 |
| `chassis power <action>` / `power <action>` | Explicit on/up/off/down/cycle/reset/diag/soft/acpi through `00/02`; reference text, state, completion and close behavior / 通过 `00/02` 执行显式电源操作，保留参考文本、状态、完成码和关闭行为 |
| `-H`, `-p` | Remote commands require a single hostname/address. UDP port defaults to 623, accepts 1..65535; dependency resolver selects one address / 远程命令必填单个主机名或地址，端口默认 623、允许 1..65535，由依赖解析一个地址 |
| `-U`, `-E` | Remote commands require a username and the environment-password flag. UTF-8 1..16 / 1..20 bytes; `IPMITOOL_PASSWORD` takes precedence over `IPMI_PASSWORD`, including an empty primary value that is rejected / 远程命令必填用户名及环境凭据开关，UTF-8 长度分别为 1..16 / 1..20 字节，首个变量优先，即使其为空也不改用后备值 |
| `-I lanplus`, `-C 17`, `-L USER[+]` | Only supported interface/suite/privilege; current SDK defaults and RAKP role `0x02` retained / 仅支持该接口/套件/权限，保留当前 SDK 默认值与 RAKP role `0x02` |
| `-N`, `-R` | Exchange seconds 1..60 (default 2). `-R 1` sets one transport attempt per request. Multi-read LAN, SDR/sensor, FRU, SEL list and export, user, channel-cipher, session-enumeration and DCMI temperature, asset tag and controller ID acquisitions also have a 10-second overall limit, excluding resolution/login/close. Commands use their documented request flows. / 单次交换时限 1..60 秒（默认 2）。只接受 `-R 1`，每条请求仅尝试传输一次。多次读取的 LAN、SDR/sensor、FRU、SEL 清单与导出、用户、通道套件、会话枚举及 DCMI 温度、资产标签和控制器标识采集另有 10 秒整体时限，不含解析/登录/关闭。各命令使用各自文档定义的请求流程。 |
| `-c` | Selects CSV for filtered `sdr list` (full, compact, event), `sdr elist`, `sdr type/entity/get/readraw`, `sensor reading`, `sel list/elist/get/readraw`, `user summary`, `user list`, `channel getciphers` and `session info`. Bare `sdr list` and `sdr list all` already print CSV. / SDR 分类短表（full、compact、event）、SDR 扩展表、按传感器类型筛选的清单及前述传感器、SEL、用户、通道和会话命令均可用此选项输出 CSV。裸 `sdr list` 和 `sdr list all` 默认输出 CSV。 |
| `-h`, `-V` | Local help and moonipmi identity, with no connection; not ipmitool help/version equivalence / 本地帮助及 moonipmi 身份，不连接；尚非参考帮助/版本一致 |

Options precede the command. Separate/attached values, short flag clusters, `--`
and last-value precedence for repeated host/port/username are supported. Numeric
channel/port/suite arguments accept decimal, hexadecimal and octal forms. Other
option-order permutations, all getopt edge cases, hostname/IP-family behavior,
signals, broken pipes and terminal behavior have not passed full acceptance.

选项放在命令之前，支持分离/附加值、短开关组合、`--` 及重复 host/port/username 的末次值。
通道/端口/套件编号接受十进制、十六进制和八进制形式。其他选项顺序、全部 getopt 边界、主机名/
IP 家族行为、信号、断管及终端行为尚未通过完整验收。

Numeric syntax is checked before conversion: C leading ASCII whitespace, one
optional sign, decimal digits, a leading-zero octal form or one `0x`/`0X` hexadecimal
prefix. Underscores and repeated prefixes are rejected. This fixes the reviewed
`-C1_7 -V` and `-p0x0x26f -V` acceptance errors; existing option ranges still apply.

转换前先检查数字语法：C 前导 ASCII 空白、至多一个符号、十进制数字、前导零八进制或单个
`0x`/`0X` 十六进制前缀；拒绝下划线和重复前缀。修复审核发现的 `-C1_7 -V` 与
`-p0x0x26f -V` 错误接受情况，既有选项取值范围继续适用。

Alert output uses the reference's complete labels, spacing and blank line after
each destination. Acknowledge/type/timeout/retry/gateway/IPv4/MAC fields reuse the
library decoders; unknown address formats omit the address lines. The destination
printed is the returned type byte, not the requested selector. `print` is case
insensitive, as in the reference. There is no syntax for an automatic-channel
single destination: a destination follows an explicit channel. Extra arguments,
command-specific help and other dispatch/getopt edges are not fully aligned.

告警输出包含参考的完整标签、空格及每项目的地后的空行，确认/类型/时限/重试/网关/IPv4/MAC
复用库解码；未知地址格式省略地址行。显示响应类型内的目的地字节，不替换成请求选择器。
`print` 按参考不区分大小写；单目的地必须跟在显式通道之后，不提供自动通道单项语法。
多余参数、命令专用 help 及其他分发/getopt 边界尚未完整对齐。

Like reference print-all, a completed enumeration prints successful entries,
continues past failed/short entries and exits 0. The CLI retains its own stderr
diagnostics, including an explicit diagnostic where the reference silently skips
a short entry. Single-destination failures exit 1. Reads complete before rendering;
a later exchange failure/deadline produces no earlier entries, unlike reference
incremental output. Error text, abort/close and partial-output decisions remain
open; no alert configuration, delivery/test or statistics-clear command is exposed.

与参考 print-all 一样，完成的枚举输出成功项，跳过失败/短响应项并继续，退出 0。
stderr 保留本库诊断文本，参考静默跳过短项时本库仍给出诊断。单项目的地失败退出 1。
先完成采集再呈现；后续交换失败/超时不会输出之前条目，与参考逐项输出不同。
错误文本、中止/关闭及部分输出仍待裁决，不提供告警配置、发送/测试或统计清零路径。

Authentication defaults still differ from ipmitool's default interface, automatic
cipher choice and Administrator privilege. Explicit `-L USER+` gives both tested
clients role `0x02`; `-L USER` retains moonipmi role `0x02` versus reference `0x12`.
No role/default change or downgrade was made. `-P/-f/-a`, verbose packet logs,
other interfaces/ciphers/privileges, configuration writes and statistics clearing
are unsupported. Missing/empty credentials fail before connecting, with no prompt
or anonymous fallback. Credentials are not included in CLI diagnostics.

认证默认值仍与参考的默认接口、自动套件选择及 Administrator 不同；实测显式 `-L USER+` 时双方
role 为 `0x02`，`-L USER` 时本库仍为 `0x02`、参考为 `0x12`。未改变权限/默认值或添加降级。
不支持 `-P/-f/-a`、详细报文日志、其他接口/套件/权限、配置写入和统计清零；缺失/空凭据在连接前
失败，不提示输入或回退匿名认证，CLI 诊断不含凭据。

## MC identity reads / MC 身份读取

`mc/bmc guid` supports explicit and automatic encodings, including the reference's
unknown-mode auto fallback. Version text, encoding warnings, dump hex and uint32
SEL timestamps match the fixed reference. `mc/bmc getsysinfo` covers all six named
strings, including short-block zero filling, extra truncation, NUL termination,
nonzero encoding block counts and positive-completion partial text with exit zero.
The strict SDK methods remain separate. See [identity API and boundaries](IDENTITY.md).

`mc/bmc guid` 支持显式及自动编码，包括参考的未知模式 auto 回退；版本文本、编码警告、Dump 十六进制
及 uint32 SEL 时间与固定参考一致。`mc/bmc getsysinfo` 覆盖六项字符串，保留短块补零、额外块截断、
NUL 终止、非零编码块数及正完成码部分文本零退出。严格 SDK 方法保持独立，详见[身份 API 与边界](IDENTITY.md)。

The direct CLI checker records **197 executions / 99 leaves per platform**: 97
complete matches, one signed-`char` length-128 difference and one safe length-255
boundary. It includes unknown modes, both aliases, a non-UTC timezone, all six
parameters and completion/metadata failures.

直接 CLI 检查器每平台执行 197 次、形成 99 个叶项：97 项完整一致，1 项 signed-char length-128
差异及 1 项 length-255 安全边界，覆盖未知模式、两个别名、非 UTC 时区、六参数和完成码/元数据失败。

## Management status / 管理状态

The two MC reads use case-sensitive reference command names and the `bmc` alias.
As in the reference dispatcher, trailing arguments after `getenables` or `watchdog
get` are ignored; they are never interpreted as configuration or another command.
Getenables prints all seven defined flag labels at width 40. Watchdog prints use,
running/logging state, action and raw flag bytes, pre-timeout settings, all eight
expiration bits in bit order (including reserved labels), and both unsigned 16-bit
100-ms countdowns in seconds with exactly one decimal. They read status only;
`setenables`, watchdog `set/reset/off` and MC reset remain unsupported.

两条 MC 读取使用参考大小写敏感命令名及 `bmc` 别名。按参考分发器，`getenables` 或
`watchdog get` 后的多余参数会被忽略，不解释成配置或另一命令。全局使能按 40 列标签输出七个
定义位；看门狗输出用途、运行/日志、动作及原始标志字节、预超时、按位序列出的全部八个到期位
（含保留标签），以及两个无符号 16 位 100-ms 倒计时，秒数固定一位小数。只读取状态，仍不支持
`setenables`、看门狗 `set/reset/off` 或 MC reset。

Successful reads print the complete reference text and exit 0; acquisition errors
have no status stdout and exit 1. The existing strict 1/8-byte decoders reject extra
or short successful responses; the reference ignores extra bytes and reads short
layouts without checks. Error text, abort/close and post-output close failures
remain distinct. No existing authentication, precision or LAN error policy changed.

成功读取输出完整参考文本并退出 0，采集错误不输出状态且退出 1。沿用严格 1/8 字节解码器，拒绝
多余字节及短响应；参考忽略多余字节并无检查地访问短布局。错误文本、中止/关闭及输出后关闭失败
仍有差异，不改变既有认证、精度或 LAN 错误策略。

The [stored self-test CLI](SELFTEST_CLI.md) adds `mc/bmc/chassis selftest` using the
existing two-byte decoder. The reference MC/chassis texts, flag order and result
exits differ; an unhealthy MC result prints status, closes the session and then
exits 1 with no extra stderr. These reads do not initiate tests or reset anything.

[已有自检结果 CLI](SELFTEST_CLI.md)复用两字节解码器，接入 `mc/bmc/chassis selftest`。
参考 MC/机箱文本、位顺序和结果退出码不同；MC 非健康结果打印状态、关闭会话后退出 1，不附加
stderr。读取不发起测试或复位。

The [chassis status CLI](CHASSIS_CLI.md) adds `chassis status` and both power-status
forms. It preserves every normal reference field, optional front-panel output,
event trailing spaces, and the single `00/01` request. All three accept ignored
trailing arguments as in the reference and exit 0 on a valid complete response.
The existing 3/4-byte decoder also applies to power status: unlike the reference,
one/two-byte prefixes or extra bytes fail. The status commands never send
power or identify actions.

[机箱状态 CLI](CHASSIS_CLI.md)新增完整 `chassis status` 及两个 power-status 入口，保留全部正常
参考字段、可选面板输出、事件尾随空格及单次 `00/01` 请求。三者均按参考忽略尾随参数，完整合法
响应退出 0。电源状态也沿用严格 3/4 字节解码器；参考接受的一/两字节前缀或多余字节仍失败。
这些状态查询不会触发电源控制或机箱识别。

The [supported restore-policy query](POWER_RESTORE_POLICIES.md) adds
`chassis policy list`. It sends only `00/06` with fixed NO_CHANGE `03`, and prints
all supported policies with the reference order and trailing spaces. Reserved
bits and extra response bytes are retained by the API; policy selection remains
unsupported. Its error/cleanup differences and broader CLI decisions stay open.

[恢复策略支持查询](POWER_RESTORE_POLICIES.md)新增 `chassis policy list`，仅发送固定 NO_CHANGE
`03` 的 `00/06`，按参考顺序及空格列出全部支持策略。API 保留保留位和额外响应字节，仍无策略
设置；错误/清理差异及其他 CLI 裁决保持未决。

The [stored restart-cause CLI](RESTART_CAUSE_CLI.md) adds `chassis restart_cause`
using one empty `00/07` read. It prints all known and reserved cause values with
the exact reference text; channel/reserved bits add no output. The existing
strict two-byte decoder, diagnostics and cleanup differences remain. It does not
initiate a restart or add any controls.

[已存重启原因 CLI](RESTART_CAUSE_CLI.md)新增单次无参数 `00/07` 读取，完整输出已知和保留原因的
参考文本，不输出通道/保留位。沿用严格两字节解码器，诊断/清理差异保留，不发起重启或增加控制。

[Boot option reads](BOOT_OPTIONS.md) are now available in the library, including
the complete five-byte Boot Flags decoder. The API's earlier comparison uses the
synthetic library example and explicit field projections. A separate
[parameter-5 CLI](BOOT_FLAGS_CLI.md) now prints the complete normal reference
output through `chassis bootparam get 5 [set-selector]`. The later [boot state
CLI](BOOT_STATE_CLI.md) adds complete normal output for parameters 0..4, and
[Boot Initiator Info](BOOT_INITIATOR_CLI.md) adds parameter 6's channel/session/
reference timestamp output. The later [mailbox hex CLI](BOOT_MAILBOX_CLI.md) adds parameter 7.
Only parameters 0..7 are supported; other parameters
and writes are rejected.
Operator permission on real hardware is unverified.

[启动参数读取](BOOT_OPTIONS.md)的此前库字段投影证据保持。[参数 5 CLI](BOOT_FLAGS_CLI.md)现已
接入完整正常输出，[启动状态 CLI](BOOT_STATE_CLI.md)扩至参数 0–4，[启动发起者信息](BOOT_INITIATOR_CLI.md)
新增参数 6，后续[邮箱十六进制 CLI](BOOT_MAILBOX_CLI.md)加入参数 7；当前仅支持 0–7，其他参数及写入拒绝，
Operator 实机权限未验证。

The [mailbox block API](BOOT_MAILBOX.md) reads and decodes parameter 7 as binary
blocks with block-zero IANA numbers. The [explicit single-block CLI](BOOT_MAILBOX_CLI.md)
formats hex output. [IANA loading](IANA_NAMES.md) tries user then configured system
paths, with an optional `IPMI_IANA_FILE` override. Full registry data supply,
initialization failures, mailbox text and enumeration remain open.

[邮箱块 API](BOOT_MAILBOX.md)的旧证据与新[正式显式单块十六进制 CLI](BOOT_MAILBOX_CLI.md)分开；
[名称加载](IANA_NAMES.md)先查用户路径再查构建配置的系统路径，显式文件优先；完整表供应、
初始化失败行为、文本/枚举仍缺，诊断示例仅用于回环模拟。

[`mc info` / `bmc info`](MC_INFO_CLI.md) now print complete normal identity text
through the existing Device ID API. Manufacturer names use the shared IANA
loader, and the pinned software's 831-record OEM product table is included with
its BSD notice. Full default registry supply/redistribution and name-loading
failure differences remain open; selected-file normal matches do not close them.

[`mc info` / `bmc info`](MC_INFO_CLI.md)现已通过既有 Device ID API 输出完整正常身份文本，
制造商名使用共用加载器，831 条固定 OEM 产品表附带 BSD 版权与条款。完整默认注册表供应/再分发及
名称加载失败差异仍未解决，选定文件下正常匹配不代表这些缺口闭合。

`lan print` and `printconf` now render all 21 fields in reference order. SNMP
community bytes use C-string semantics: output stops at the first NUL without
requiring UTF-8. Counted cipher IDs are capped at sixteen; invalid oversized ID,
privilege and password-policy layouts print `None` or `Not Available` and continue.
Non-VLAN completion failures retain previous stdout and exit 1; VLAN completion
failures are ignored. A failed selected-channel check stops before any
configuration read. The initial check reports an invalid channel and the second
reports that the channel is unsuitable for LAN. Get Channel Info completion
code 0xcc produces just the channel message. Other nonzero codes also report
the completion reason. Expected failures close the session. A ten-second overall bound and
explicit errors for responses too short to read safely are retained;
the reference's out-of-bounds tail reads are not reproduced. See the
[decision register](PARITY_DECISIONS.md).

Automatic selection reports Get Channel Info rejections to stderr as it probes
channels 1 through 13. A probe returning 0xcc is skipped silently. Selection
continues until the first LAN channel or the end of the search.

`lan print`/`printconf` 现已按参考顺序输出全部 21 项。SNMP community 按 C 字符串在首个
NUL 停止，保留非 UTF-8 字节；计数套件 ID 最多十六项，超长 ID、权限和密码策略布局分别显示
`None`/`Not Available` 后继续。非 VLAN 完成码失败保留已有 stdout 并退出 1，VLAN 失败忽略；
所选通道检查失败时停止读取配置。首次检查报告通道无效，第二次报告通道不适用 LAN。
Get Channel Info 返回 0xcc 时只打印该阶段的通道错误，其他非零完成码还会打印完成原因。
预期失败路径关闭会话。整体十秒上限及短数据安全错误继续保留，不复制参考越过返回字节的读取。
详见[裁决记录](PARITY_DECISIONS.md)。

自动发现按顺序探测通道 1 至 13，并将 Get Channel Info 的拒绝原因写到 stderr。返回
0xcc 的通道直接跳过。发现持续到首个 LAN 通道或探测结束。

The [LAN cipher/policy SDK](LAN_POLICY.md) remains independently usable without
reading SNMP. The [IPv4 header and ARP SDK](LAN_IPV4_HEADER_ARP.md) decodes parameters
7, 10 and 11 with exact intervals.

[LAN 套件/策略 SDK](LAN_POLICY.md)仍可独立使用且不读取 SNMP；[IPv4 头和 ARP SDK](LAN_IPV4_HEADER_ARP.md)
解码参数 7、10、11 并保留精确间隔。

The [IPv4 header and ARP SDK](LAN_IPV4_HEADER_ARP.md) decodes parameters 7,
10 and 11. Its comparison covers the three reference display lines, including
the whole-second display of an interval stored in half-second units.

[IPv4 头和 ARP SDK](LAN_IPV4_HEADER_ARP.md)解码参数 7、10、11。对照涵盖三行参考显示，
包括按半秒存储的间隔在参考工具中的整秒显示。

`lan6 print <channel> support` reports capability flags for a single explicit
channel. The three flags use bits 0 through 2 after the revision byte. The CLI
prints the reference's request notice to stderr on success and reports the
completion reason on rejection. A response missing the flags fails locally.

`lan6 print <channel> support` 读取指定通道的一个能力参数。修订字节后的第 0 至 2 位对应三项能力。
正常读取和拒绝均会向 stderr 输出参考的读取提示，拒绝时追加完成码原因。缺少能力字节时会报错。

`lan6 print <channel> enables` prints the configured addressing mode under
`IPv6/IPv4 Addressing Enables`. The full byte after the revision selects
`ipv4` (0), `ipv6` (1) or `both` (2).

`lan6 print <channel> enables` 在 `IPv6/IPv4 Addressing Enables` 下显示配置的地址启用模式。
修订字节后的完整字节对应 `ipv4`（0）、`ipv6`（1）或 `both`（2）。

The `traffic_class` and `static_hops` selectors require a value byte after
the revision. They print it as an unsigned decimal from 0 through 255.

`traffic_class` 和 `static_hops` 要求修订字节后有一个数值字节，按 0 至 255 的无符号十进制显示。

`flow_label` requires three bytes after the revision. Like the fixed reference,
the CLI combines all three bytes in big-endian order and displays the full value.

`flow_label` 要求修订字节后有三个数据字节。CLI 按固定参考将三个字节原样按大端合并后显示完整数值。

`lan6 print <channel> status` reports the capacity limits for static and dynamic
IPv6 addresses. The third data byte supplies the DHCPv6 and SLAAC support bits.
The CLI requires all three data bytes after the revision.

`lan6 print <channel> status` 显示静态和动态 IPv6 地址的容量上限。第三个数据字节含
DHCPv6 和 SLAAC 支持位。CLI 要求修订字节后有完整的三个数据字节。

`lan6 print <channel> static_addr <index>` requires a one-byte record index.
A complete reply carries 20 bytes after the revision. For example, the synthetic
record at index 2 displays `Enabled: yes`, `2001:db8:0:1::20/64` and
`Status: active`.

`lan6 print <channel> static_addr <index>` 必须指定一个字节的记录索引，完整响应在修订字节后有
20 个字节。例如索引 2 的合成记录显示 `Enabled: yes`、`2001:db8:0:1::20/64` 和
`Status: active`。

`lan6 print <channel> dynamic_addr <index>` reads one dynamic record with
the same 20-byte data length. `Source/Type` reports the recorded source.
The synthetic example at index 2 shows `SLAAC`, `2001:db8:0:1::32/64`
and `active`.

`lan6 print <channel> dynamic_addr <index>` 读取一条动态记录，修订字节后同样有 20 个数据字节。
`Source/Type` 显示记录中的地址来源。索引 2 的合成示例显示 `SLAAC`、
`2001:db8:0:1::32/64` 和 `active`。

`lan6 router-policy <channel>` and `lan6 router-slots <channel>` read only
parameter 64 or 73 of IPMI Table 23-4, respectively, on an explicit channel
1–14. Policy shows independent static/dynamic flags and raw reserved bits.
The specified static-first preference is not evidence of a selected route.
The second command reports capacity, where raw zero means info sets are
unsupported and one is below the specified minimum. A missing parameter,
reported zero and a malformed reply are separate outcomes. No router,
address, or info set is contacted or enumerated. The synthetic CLI check is
`python3 tools/lan6_router_check.py`.

这两个命令分别只读指定通道的一个参数，显示已配置来源或动态信息槽位容量，不报告当前路由选择。
零容量、返回不支持和错误长度分别处理；不探测、枚举或访问任何路由器。

`lan6 router-prefix-status <channel> <index>` reads only parameter 76.
It verifies the echoed selector, separates 0–128 from the FFh unspecified
sentinel and keeps other values raw. `lan6 router-hop-limit <channel>`
reads only optional parameter 78, whose value is not associated with an
indexed entry. Zero is unspecified ([RFC 4861 §4.2](https://www.rfc-editor.org/rfc/rfc4861#section-4.2));
it does not prove that an advertisement was received. Neither command reads
router addresses, discovers a router or verifies active configuration.

前缀状态核对回显索引，区分 0–128、明确未指定与保留值。可选广告跳数与槽位无关，零不表示
已收到广告。两个命令均不读取路由器地址、不发现设备、不确认活动设置。

## Chassis power control / 机箱电源控制

`chassis power on|up|off|down|cycle|reset|diag|soft|acpi` and the corresponding
`power` shortcuts send exactly one Chassis `00/02` action. `PowerControlAction`
exposes the same six values in the SDK. Successful responses print
`Chassis Power Control: ...`; completion errors use the reference text and exit 1.
Extra success data is ignored. A late command response is an uncertain outcome,
not a success, and is never retried. Close Session completion/timeout diagnostics
are retained without changing the already determined command exit code. Help and
invalid actions never send a control. Real hardware permission is unverified.

`chassis power on|up|off|down|cycle|reset|diag|soft|acpi` 及对应 `power` 快捷入口仅发送一次
Chassis `00/02`。`PowerControlAction` 在 SDK 暴露相同六个值。成功响应输出
`Chassis Power Control: ...`；完成码错误使用参考文本并退出 1，额外成功数据被忽略。
命令响应迟到属于结果不确定，不打印成功且绝不重试；Close Session 完成码/超时诊断保留，
但不改变已确定的命令退出码。帮助和无效操作不发送控制，实机权限未验证。

`tools/power_control_cli_check.py` records **64 executions / 32 leaves per platform**,
covering both aliases, all six actions, synthetic power-state changes, help/invalid
input, extra arguments/data, completion errors, late responses and close failures.
All cases compare stdout/stderr/exit/state/read order against the fixed reference.

`tools/power_control_cli_check.py` 每平台执行 64 次、形成 32 个叶项，覆盖两个别名、六类动作、
合成电源状态变化、帮助/无效输入、多余参数/数据、完成码错误、响应迟到和关闭失败；
全部对照固定参考的 stdout/stderr/退出/状态/读取顺序。

## POH and identify / 通电计数与识别

`chassis poh` matches the reference's single-precision day/hour/minute text while
preserving exact API arithmetic. `chassis identify` supports default, numeric
interval and force requests, including reference numeric syntax, force warning,
late-response uncertainty and close diagnostics. The aux checker runs
**66 executions / 34 leaves per platform**, comparing output, exit, request bytes
and close behavior for normal and failure cases.

`chassis poh` 对齐参考单精度天/小时/分钟文本，SDK 仍保留精确计算。`chassis identify`
支持默认、数字 interval 和 force 请求，保留参考数字语法、force 警告、响应迟到的不确定性和关闭诊断。
辅助检查器每平台执行 66 次、形成 34 个叶项，对照正常及失败场景的输出、退出码、请求字节和关闭行为。

## Read-only inspection choices / 只读诊断入口

- Save captures from an authorized controller with `sdr dump`, `sdr device-dump`,
  `sel writeraw` or `fru read`. These commands never overwrite an existing file.
  Record the source and batch separately. The two SDR exports use the same raw format.
- Inspect saved captures with `sdr readraw <file>`, `sel readraw <file>` or
  `fru decode <file>` without a BMC address or credentials.
  Use completed, stable capture files. The reader checks for regular-file paths
  and compares size, modification time and status-change time on the open file.
  Detected changes fail without output. These checks are not an atomic snapshot
  or a guarantee about files in a concurrently modified directory.
- Use `sdr get <name>` for a supported local sensor reading or for Event-Only
  and local logical FRU locator metadata. Use `sdr thresholds <name>` and
  `sdr hysteresis <name>` for settings,
  or `sdr event-enables <name>` and `sdr event-status <name>` to tell settings and
  reported events apart.
- To compare classification, use `sdr sensor-type <name>`. To inspect one
  calibration row, use `sdr factors <name> <byte>`; `sdr dynamic-value <name>`
  opts into the standard two-step reading. `sdr dynamic-thresholds <name>`
  converts reported settings without a new measurement. These named diagnostics
  do no writes.

从已授权的控制器采集时，`sdr dump`、`sdr device-dump`、`sel writeraw` 和 `fru read`
都不会覆盖已有文件。两种 SDR 导出使用相同的原始格式，来源和批次需另行记录。
用 `sdr readraw`、`sel readraw` 或 `fru decode` 离线查看，无需设备地址或凭据。
建议使用已写完的稳定文件。读前后检查同一打开文件的大小、修改时间和状态变更时间；若发现变化
则不输出。这不是原子快照，不能保证并发修改目录中的文件一致。
用 `sdr get` 查看本地传感器读数、Event-Only 记录或本地逻辑 FRU 定位信息。
阈值、滞回设置、事件开关和事件状态各有只读命令。用 `sdr sensor-type` 核对分类，
用 `sdr factors` 查询指定原始字节的系数。`sdr dynamic-value` 先取读数，再查询可用样本对应的系数。
`sdr dynamic-thresholds` 则明确选择换算已报告阈值，不读取实时测量值。

## SDR info and sensor reads / SDR 信息与传感器读取

`sdr info` reports repository metadata. SDR and sensor lists accept up to
64 repository records. Named SDR diagnostics, `sensor get` and `sensor reading`
accept up to 1024. Both paths have a ten-second acquisition limit and validate
the entire chain before polling. Empty repositories are never rebuilt.
Offline `sdr readraw` accepts up to 4096 records.

Lists expand supported shared Compact records. Only `sdr get` resolves a
derived member name, and ambiguity stops the command before polling.
Ordinary lookups use the first exact printable ASCII name in repository order.

SDR lists use fixed conversions. `sensor list` and `sensor reading` also
request factors for available standard `0x70` Full analog threshold samples.
For fixed Full threshold sensors, `sensor list` reads threshold settings
through `04/27`. Masked, unavailable and dynamic settings show `na`.
Malformed nonempty threshold replies fail without a partial list.
No threshold settings are written.

`sensor reading <id>...` traverses once and reads only named sensors. It matches
reference case-sensitive lookup, text/CSV formatting, repeated and missing names,
Compact/discrete/unavailable branches and recoverable exit behavior. Transport
failures remain fail-closed; extra reading bytes retain a strict local error.
The separate `sensor get <name>` supports one local Full analog threshold or
Compact discrete sensor in text only, with no fallback to later matches.
It makes one reading request. Full sensors display raw thresholds from
the advertised source; the device is queried for those only when declared
readable. Compact sensors are never queried for thresholds. Known presence
layouts report an explicit result, with uncertain states distinct from absent.
Other routes and threshold writes remain unsupported. Bare `sdr list` and
`sensor list` always emit CSV. Use `sdr elist` for an extended text table.
See [SDR scope and evidence](SDR.md) for exact
formatting and the **85-execution/52-leaf** checker.

`sdr info` 显示仓库元数据。SDR 和传感器清单的仓库上限为 64 条。
按名 SDR 诊断、`sensor get` 和 `sensor reading` 的仓库上限为 1024 条。
两类采集都限时 10 秒，先校验整条记录链再读取传感器，不重建空仓库。
离线 `sdr readraw` 最多读取 4096 条。

清单会展开受支持的共享 Compact 记录。按名命令中，只有 `sdr get` 能解析派生的成员名，
遇到歧义会在读数前停止。普通名称按仓库顺序选择首个完全匹配的可打印 ASCII 名称。

SDR 清单使用固定换算。`sensor list` 和 `sensor reading` 还会查询标准 `0x70` Full
模拟阈值传感器可用样本的系数。对固定换算的 Full 阈值传感器，`sensor list` 通过
`04/27` 读取阈值设置。掩码未声明、不可用或动态换算的设置显示 `na`。
非空畸形阈值回复会使整份清单失败，不输出部分结果。命令不修改阈值。

`sensor reading <id>...` 一次遍历且仅读取命名传感器，对齐参考大小写查找、文本/CSV、重复/缺失名称、
Compact/离散/不可用分支及可恢复退出行为；传输失败仍中止，多余读数字节保留严格本地错误。
独立的 `sensor get <name>` 仅支持一个本地 Full 模拟阈值或 Compact 离散传感器的文本详情。
只读一次传感器；Full 依声明来源取六个阈值，Compact 不查阈值。识别到在位布局时，未知和缺席
分别显示。不转读同名项，不是完整参考 verbose 行为。
仍不支持其他路由和阈值写入。裸 `sdr list` 与 `sensor list` 始终输出 CSV。
需要扩展文本表时请用 `sdr elist`。精确格式及每平台
**85 次执行、52 个叶项**的检查见 [SDR 范围与证据](SDR.md)。

### Saved allocation reports

Run either command from the SDK root with the native CLI on your path.

```sh
moonipmi sel decode-allocation examples/sel_entry_chain/allocation.rsp
moonipmi sdr decode-allocation examples/sdr_repository_chain/allocation.rsp
```

Supply one saved direct LUN-0 logical reply. Its first two bytes identify the
command (`2c 41` for SEL, `2c 21` for the central SDR repository), followed
by the completion code and command data. The SEL example reports an unspecified
number of possible units, 16 bytes per unit and zero free units. The SDR example
reports 260 free units, a largest contiguous block of 257 units and at most 16
units per record. Its unit size is unspecified. Both commands preserve the
reported units and leave total capacity undetermined.
See [IPMI Table 31-3](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=451) and [Table 33-4](https://www.intel.com/content/dam/www/public/us/en/documents/specification-updates/ipmi-intelligent-platform-mgt-interface-spec-2nd-gen-v2-0-spec-update.pdf#page=469).

## FRU and SEL diagnostics / FRU 与 SEL 诊断

With an explicit local ID, `fru print <id>` and `fru list <id>` read one
inventory without discovery or bridging. Fields support BCD Plus, binary hex,
packed six-bit ASCII and language-dependent Latin-1 or UTF-16LE text.
Both forms also display extra fields and the reported manufacturing time.
Without an ID, `fru print` checks for the built-in FRU and follows local
logical FRU locators in SDR order.

`sel` and `sel info` print base fields and optionally read allocation
metadata through `0a/41`. `sel list` and `sel elist` require at most 256
advertised entries, even for a prefix. `first 2` and `2` read only the
first two entries. `last 2` and `-2` validate the entire chain before selecting
the last two. `elist` can look up current SDR names for local events using a
separate 64-record repository limit. Offline `sel readraw` and `sel ereadraw`
accept up to 4096 entries. For name lookup, `sel ereadraw` uses
only the supplied SDR capture when the caller declares a common controller
and batch.

The lists support selected revision-4 threshold and discrete events,
including separate Power Supply and Power Unit labels, and raw OEM layouts
except type `0xf0`. Unsupported events fail before output. Empty SEL
repositories print `SEL has no entries` to stderr.

The direct checker records **88 executions / 53 leaves per platform**: 33 complete
stdout/stderr/exit matches, two acquisition differences, 11 no-partial-output
faults and seven safe local boundaries. FRU whole-inventory reads differ from
reference area reads. Valid short FRU reads succeed here but produce a reference
offset error and partial output. SEL allocation failures are buffered without
base-info stdout, unlike the reference. SEL list adds a final repository
consistency check. These are not claimed as request-sequence matches. See
[diagnostic scope and evidence](DIAGNOSTICS.md).

显式指定本地 ID 时，`fru print <id>` 和 `fru list <id>` 仅读取一份清单，不发现或桥接。
字段支持 BCD Plus、二进制十六进制、压缩六位 ASCII 和依语言规则解释的 Latin-1 或 UTF-16LE 文本。
两种形式也会显示额外字段和报告的制造时间。
省略 ID 的 `fru print` 检查内建 FRU 支持情况，再按 SDR 顺序读取本地逻辑 FRU。

`sel` 和 `sel info` 输出基础字段，可通过 `0a/41` 读取分配信息。
`sel list` 和 `sel elist` 要求报告总数不超过 256 条，即使只取前几条也一样。
`first 2` 和 `2` 仅读取前两条，`last 2` 和 `-2` 校验整条链后选择末两条。
`elist` 可按本地事件查询当前 SDR 名称，另有 64 条 SDR 仓库上限。
离线 `sel readraw` 和 `sel ereadraw` 最多读取 4096 条日志。仅在调用者声明同一控制器和批次
并提供 SDR 文件后，`sel ereadraw` 才使用该文件中的名称。

清单支持部分 revision-4 阈值和离散事件，区分 Power Supply 与 Power Unit，
也可显示 `0xf0` 之外的原始 OEM 布局。不支持的事件在输出前失败，
空 SEL 在 stderr 输出 `SEL has no entries`。

直接检查器每平台记录 **88 次执行、53 个叶项**：33 项完整 stdout/stderr/退出对照、两项采集差异、
11 项故障无部分输出及七项本地安全边界。FRU 整仓读取不同于参考按区域读取；有效短读在本库成功，
参考则报 offset 错误并保留部分输出；SEL 分配失败时本库不输出基本信息，与参考不同；SEL 遍历后另有
一致性检查。这些均不宣称请求序列一致，详见 [诊断范围与证据](DIAGNOSTICS.md)。

## Session information / 会话信息

`session info active` uses the current selector; `session info all` follows the
latest slot count through bounded enumeration. `id` preserves full uint32 input;
`handle` truncates input to its low byte like the reference while the SDK keeps
its 0..255 contract. Valid count/header/LAN/Serial layouts render reference text
or CSV. The checker records **360 executions / 180 leaves per platform**: 126
complete output/read-sequence matches, six PPP differences, ten partial-output
differences, 26 response-length differences and 12 rejection cases. Accurate PPP
ports, strict response lengths and no partial MoonBit output are retained; no
undefined reads, zero filling or stale-field reuse are copied. See
[session scope and evidence](SESSIONS.md).

`session info active` 查询当前会话，`session info all` 跟随最新槽位计数并有界枚举。
`id` 保留完整 uint32，`handle` 按参考截断低 8 位，SDK 仍遵守 0..255 约束。
有效计数/头部/LAN/Serial 布局输出参考文本或 CSV。检查器每平台记录 **360 次执行、180 个叶项**：
126 项完整输出/读取序列对照、六项 PPP 差异、十项部分输出差异、26 项长度差异和 12 项拒绝场景。
保留准确 PPP 端口、严格长度校验及无部分输出，不复制未定义读取、补零或旧字段复用。
范围及证据见 [SESSIONS](SESSIONS.md)。

## Authentication capabilities / 认证能力

`channel authcap <channel> <privilege>` prints all reported capability fields
and preserves the authenticated role. A completion failure triggers at most one
`8e02` to `0e02` retry; a second success prints one report, while a second
failure preserves the first code. Transport errors remain fail-closed and the
SDK keeps its single-query default. Strict eight-byte responses are retained.
The checker records **200 executions / 100 leaves per platform**: 94 complete
output/read-sequence matches, three fallback-failure rejections, one extra-
response difference and two short-response observations. See
[network status scope and evidence](NETWORK_STATUS.md).

`channel authcap <channel> <privilege>` 输出全部已声明能力字段并保持认证角色。
完成码失败最多触发一次 `8e02` 到 `0e02` 回退；第二次成功只输出一份报告，
第二次仍失败保留首次完成码。传输错误继续关闭，SDK 默认仍为单次查询，成功响应严格要求八字节。
检查器每平台记录 **200 次执行、100 个叶项**：94 项完整输出/读取序列对照、
三项回退失败拒绝、一项额外响应差异和两项短响应观察。范围及证据见 [NETWORK_STATUS](NETWORK_STATUS.md)。

## DCMI capabilities and temperatures / DCMI 能力与温度

`dcmi discover` reads reference capability selectors 1–4 and prints their
complete normal text. `dcmi get_temp_reading` probes inlet, CPU and baseboard
counts, then uses the reference's entity-instance offsets and page size. Signed
values, negative zero, skipped-entity diagnostics and the final blank line match.
The checker records **34 executions / 17 leaves per platform**: nine complete
stdout/stderr/exit/read-sequence matches, four partial-output differences and
four response-length differences. Strict group/layout/count/total validation
prevents unchecked malformed-data reads; later failures produce no partial
MoonBit report. The checker covers only these two DCMI reads. See
[DCMI scope and evidence](DCMI.md).

`dcmi discover` 按参考读取能力选择器 1–4 并输出完整正常文本；`dcmi get_temp_reading`
先探测 inlet/CPU/baseboard 数量，再按参考实体实例偏移及页大小读取。带符号值、负零、
跳过实体诊断和末尾空行均对齐。检查器每平台记录 **34 次执行、17 个叶项**：九项完整
stdout/stderr/退出/读取序列对照、四项部分输出差异和四项响应长度差异。严格组标识/布局/
数量/总数校验避免越界读取，后续失败不输出本库部分报告。此检查器仅覆盖上述两条 DCMI 读取，
详见 [DCMI 范围与证据](DCMI.md)。

## Channel info and cipher lists / 通道信息与套件列表

`channel info` prints complete medium/protocol/session/vendor fields and reads
volatile then nonvolatile access settings for LAN media. `channel getciphers
<ipmi|sol>` uses bounded page reads and emits reference text or CSV, displaying
only the first 12 suites while preserving all records in the SDK. The checker
records **198 executions / 99 leaves per platform**: 77 complete output/read-
sequence matches, four access partial-output differences, four partial-parse
differences, four multiple-unknown display differences and ten rejection cases.
Multiple unknown IDs stay distinct rather than copying compiler-dependent static-
buffer aliases. Later access failures and malformed records produce no partial
MoonBit output. This check excludes `authcap`, `setaccess` and configuration changes.
See [channel scope and evidence](CHANNEL.md).

`channel info` 输出完整介质/协议/会话/厂商字段，LAN 介质依次读取活动、持久策略。
`channel getciphers <ipmi|sol>` 使用有界分页，输出参考文本或 CSV，仅显示前 12 条，
SDK 保留全部记录。检查器每平台记录 **198 次执行、99 个叶项**：77 项完整输出/读取序列对照、
四项 access 部分输出差异、四项部分解析差异、四项多未知算法显示差异及十项拒绝场景。
多未知编号保持各自真实值，不复制依赖编译器的静态缓冲区别名；后续 access 失败和畸形记录均不输出
部分结果。`authcap`、`setaccess` 和配置修改不在本批范围，详见 [通道范围与证据](CHANNEL.md)。

## User and access reads / 用户与访问读取

`user summary` uses one access read and supports text/CSV. `user list` follows
each latest maximum; `channel getaccess` uses an explicit user ID or freezes the
initial maximum for enumeration. Their normal request sequences match the
reference, including full 63-user scans. Printable ASCII names, including spaces,
commas and quotes, are emitted without extra escaping; control and non-ASCII
names fail before output. Empty names and name completion `0xcc` remain distinct
in the SDK but print as empty like the reference.

The checker records **130 executions / 67 leaves per platform**: 55 complete
stdout/stderr/exit/read-sequence matches, four partial-output differences, four
rejection cases and four safe local name boundaries. Later access/name failures
return no MoonBit partial output, while the reference retains earlier rows or
sections. Password tests, account changes, other channel commands and full CLI
parity remain outside this batch. See [user scope and evidence](USERS.md).

`user summary` 单次读取权限并支持文本/CSV；`user list` 跟随每次最新最大 ID；
`channel getaccess` 支持显式用户 ID 或固定首次最大 ID 的枚举。正常请求序列与参考一致，
包括完整 63 用户扫描。可打印 ASCII 名字（含空格、逗号和引号）不额外转义；
控制字符和非 ASCII 在输出前失败。成功空名字与名字完成码 `0xcc` 在 SDK 中保持区别，
显示时均按参考为空。

检查器每平台记录 **130 次执行、67 个叶项**：55 项完整 stdout/stderr/退出/读取序列对照、
四项部分输出差异、四项拒绝及四项本地名字安全边界。后续 access/name 失败时本库不输出部分结果，
参考保留此前行或段落。密码测试、账户修改、其他通道命令和完整 CLI 对齐仍不在本批范围，
详见 [用户范围与证据](USERS.md)。

## Focused evidence / 针对性证据

```sh
moon test cmd/moonipmi --target native --deny-warn --frozen
moon build cmd/moonipmi --target native --deny-warn --frozen
python3 tools/lan_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan-cli-comparison.json
python3 tools/lan_cli_numeric_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan-cli-numeric-comparison.json
python3 tools/lan_print_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan-print-cli-comparison.json
python3 tools/lan6_support_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan6-support-comparison.json
python3 tools/lan6_support_check.py --selector enables \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan6-enables-comparison.json
for selector in traffic_class static_hops; do
  python3 tools/lan6_support_check.py --selector "$selector" \
    --reference-profile _build/ipmitool-reference/profile.json \
    --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
    --output "_build/lan6-$selector-comparison.json"
done
python3 tools/lan6_support_check.py --selector flow_label \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan6-flow-label-comparison.json
python3 tools/lan6_support_check.py --selector status \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan6-status-comparison.json
python3 tools/lan6_support_check.py --selector static_addr \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan6-static-address-comparison.json
python3 tools/lan6_support_check.py --selector dynamic_addr \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan6-dynamic-address-comparison.json
python3 tools/lan_alert_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/lan-alert-cli-comparison.json
python3 tools/mc_identity_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/mc-identity-cli-comparison.json
python3 tools/mc_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/mc-cli-comparison.json
python3 tools/selftest_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/selftest-cli-comparison.json
python3 tools/chassis_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/chassis-cli-comparison.json
python3 tools/power_control_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/power-control-cli-comparison.json
python3 tools/chassis_aux_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/chassis-aux-cli-comparison.json
python3 tools/chassis_cli_check.py --policy-list \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/power-policy-comparison.json
python3 tools/chassis_cli_check.py --restart-cause \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/restart-cli-comparison.json
python3 tools/chassis_cli_check.py --boot-flags \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/boot-flags-cli-comparison.json
python3 tools/chassis_cli_check.py --boot-state \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/boot-state-cli-comparison.json
python3 tools/chassis_cli_check.py --boot-initiator \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/boot-initiator-cli-comparison.json
python3 tools/sdr_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/sdr-cli-comparison.json
python3 tools/diagnostics_check.py --cli \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/diagnostics-cli-comparison.json
python3 tools/network_status_check.py --cli \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/authcap-cli-comparison.json
python3 tools/session_check.py --cli \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/session-cli-comparison.json
python3 tools/diagnostics_check.py --dcmi \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/dcmi-cli-comparison.json
python3 tools/channel_check.py --cli \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/channel-cli-comparison.json
python3 tools/user_check.py --cli \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/user-cli-comparison.json
```

The LAN print checker defines 56 executions across 29 cases. Twenty-seven compare
stdout, stderr, exit status and read order for normal, discovery, alias, CSV,
synthetic SNMP, VLAN, fatal-completion, special-layout and channel-check cases.
Two check local errors for short required fields and missing counted IDs. Use
`--channel-checks` for the six selected-channel cases or `--discovery-checks` for two
automatic-selection cases covering a successful read and an exhausted search.

LAN print 检查器定义 56 次执行、29 个用例。27 项对照 stdout、stderr、退出码和读取顺序。
两项验证必需字段太短和计数 ID 缺失时的错误。`--channel-checks` 单独运行六组所选通道用例。
`--discovery-checks` 单独运行两组自动发现用例，覆盖正常读取和找不到 LAN 通道。

The focused checker uses the actual CLI argv and synthetic environment credentials
against a fixed localhost peer, independently resetting each client. It records
41 executions / 26 leaves: ten complete stdout/stderr/exit/read-sequence matches,
eleven moon-only boundaries/default/help checks and five retained differences.
Normal cases include discovery/explicit channels, hex/octal arguments, counter
zero/65535, CSV/attached/clustered/repeated options and both password variables.
Its trace allowlist permits only statistics/channel reads and the existing
reference/session initialisation; it rejects writes and clearing. Five retained differences cover the role lookup bit, no LAN,
changed medium, completion denial and an extra statistics byte: error text, local
abort/remote-close policy and strict 18-byte statistics decoding remain distinct.
Short responses, partial results and other [pending decisions](PARITY_DECISIONS.md)
are not closed by normal invocation matches.

检查器用真实 CLI argv 和合成环境凭据访问固定本地模拟对端，每个客户端独立重置。记录 41 次执行、
26 个叶项：10 项完整 stdout/stderr/退出/读取顺序一致，11 项本库边界/默认值/帮助，以及 5 项保留
差异。正常情况含发现/显式通道、进制、零/65535 计数、CSV/附加/组合/重复选项和两个凭据变量。
trace 白名单只允许统计/通道读取及既有参考/会话初始化，拒绝写入和清零。保留差异为 lookup 位、无 LAN、介质变化、完成码
拒绝及统计多余字节；错误文本、本地中止/远端关闭策略和严格 18 字节统计解码仍不同。短响应、部分
结果及其他[待裁决事项](PARITY_DECISIONS.md)不因正常调用一致而关闭。

The numeric checker defines 12 executions across six leaves. It runs `-V` with
decimal, octal, hexadecimal and signed forms, plus invalid underscores and
repeated prefixes. It checks acceptance and exits without connecting or
reading credentials.

数值检查器定义 12 次执行、6 个叶项，使用 `-V` 检查十进制、八进制、十六进制、有符号形式及
非法下划线和重复前缀的接受行为与退出码。检查无需连接或读取凭据。

The alert CLI checker records 34 executions / 19 leaves: nine complete alert
stdout/stderr/exit/read-order matches, two affected statistics regressions, four
retained diagnostic/cleanup differences and four local rejections. It covers
automatic first/last channels, explicit channels, single/all destinations,
zero/maximum ranges, both LAN media, masks, unknown formats/types, non-echoed bytes,
hex/octal/signed arguments and CSV/attached options. Its command allowlist rejects
configuration writes, alert transmission and statistics clearing. These bounded
cases do not close the earlier five statistics differences, short responses or
other CLI acceptance.

告警 CLI 检查器记录 34 次执行、19 个叶项：9 项告警完整 stdout/stderr/退出/读取顺序一致、
2 项受影响统计回归、4 项保留的诊断/清理差异和 4 项本地拒绝。覆盖发现首个/最后通道、显式通道、
单项/枚举、零/最大范围、两种 LAN 介质、掩码、未知格式/类型、不回显字节、进制/符号及 CSV/附加选项。
命令白名单拒绝配置写入、告警发送和统计清零。这些有界用例不关闭先前 5 项统计差异、短响应或
其他 CLI 验收。

The MC CLI checker has 52 executions / 30 leaves: 16 complete MC text/exit/read
matches, two affected LAN regressions, four retained completion/length/cleanup
differences and eight moon-only boundaries (two short layouts and six rejected
commands). It covers both aliases, CSV/trailing arguments, flags including reserved
bits, every use/action/interrupt value, expiration labels and zero/65535 countdowns.
Only empty-payload status reads and the established LAN regression/session reads
are allowed; watchdog reset/off/set, global-enable writes and MC reset are rejected
before connecting. No real credentials, device effects or family-wide acceptance
are inferred.

MC CLI 检查器含 52 次执行、30 个叶项：16 项完整 MC 文本/退出/读取一致、2 项 LAN 回归、
4 项保留完成码/长度/清理差异，以及 8 项本库边界（2 项短布局、6 项命令拒绝）。覆盖两个别名、
CSV/尾随参数、含保留位的标志、全部用途/动作/中断值、到期标签及零/65535 倒计时。白名单只允许
无参数状态读取及既有 LAN 回归/会话读取；看门狗 reset/off/set、使能写入及 MC reset 在连接前
拒绝。测试使用合成凭据和只读模拟。完整功能族仍待验收。

See the command-specific checkers for stored self-test results, chassis status,
restore policies and restart causes.
[Self-test](SELFTEST_CLI.md), [chassis status](CHASSIS_CLI.md),
[restore policies](POWER_RESTORE_POLICIES.md), [restart cause](RESTART_CAUSE_CLI.md).

已有自检结果、机箱状态、电源恢复策略和重启原因各有独立的检查模式。
[自检](SELFTEST_CLI.md)、[机箱状态](CHASSIS_CLI.md)、[恢复策略](POWER_RESTORE_POLICIES.md)、[重启原因](RESTART_CAUSE_CLI.md)。

Reference: pinned [`ipmi_lan_stats_get`, `ipmi_lan_alert_print`/`print_all` and LAN dispatchers](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp.c)
and [global short options](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_main.c).
Management reference: [`ipmi_mc_get_enables`, `ipmi_mc_get_watchdog` and MC dispatch](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_mc.c).
