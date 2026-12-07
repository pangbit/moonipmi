# ipmitool parity acceptance matrix / 逐项验收矩阵

[English](IPMITOOL_PARITY_MATRIX.en.md)

状态：**P1 及选定只读实现进行中；没有任何行已通过完整一致验收。** 参考提交、阶段、冲突 K01–K10 与最终门槛见[计划](IPMITOOL_PARITY_PLAN.md)。
[机器可读入口清单](ipmitool-parity-inventory.json)固定 38 个注册命令与 12 个接口；C39 是通用 `help`，D 行是独立 `ipmievd`。
每个注册入口各占一行，避免把别名、OEM 或条件编译功能从范围中移除。

## 阅读与执行规则 / Rules

- `N` = NOT_IMPLEMENTED；`P` = PARTIAL；`U` = UNVERIFIED；`D` = DIVERGENT。这些是当前差距标签，均不是 PASS。
- 所有行都还需要 P1 的叶用例展开和固定构建证据。依赖缺失再加 `BLOCKED_ENV`，冲突未决定加 `BLOCKED_DECISION`；不把阻塞改成“不适用”。
- `R` = 读取设备；`W` = 改变设备/配置/事件；`F` = 本地文件；`T` = 终端；`L` = 本地驱动/服务；`V` = 厂商或扩展硬件。
  R 也可能产生日志、预留或占用资源；W 不代表已经获准执行。远程最低权限由目标策略和参考用例确定，所有权限拒绝路径均需测试。
- 下表每行的“专项验收”都必须叠加 G0–G7 通用用例；同一单元格中的各子命令/参数组必须分别生成 ID，不能只测一个代表即将整行通过。
- 叶 ID 采用 `C12.print.word.short-count` 这样的稳定名称，并附 build/interface/privilege/fixture 维度。已有测试只能回填其实际覆盖的叶项。
- **P1 仅在合成本机对端运行参考帮助及已有只读叶项；不接触真实 BMC。W 类仅限已明确授权的 Chassis `00/02` 电源控制及 `00/04` 识别，其余有状态开发仍未获授权。** 选定 P3 只读叶项已沿用现有会话实现，其余 P2–P7 工作仍未完成。

## 通用验收维度 / Common cases

| ID | 每个适用叶项必须记录和比较 |
|---|---|
| G0 | 固定 reference/实现 SHA、二进制与数据文件哈希、构建 profile、环境、原始 argv/stdin、初始状态；两个客户端分别重置 fixture |
| G1 | 默认调用、每个有效分支、别名/大小写/前缀、可选参数顺序、组合、帮助；缺失、多余、非法、最小/最大/越界输入 |
| G2 | stdout、stderr、退出码、CSV/verbose、字节序、长度、单位/精度、文本/排序、文件字节；不能只检查进程退出或少数字段 |
| G3 | 完整请求顺序、发现/认证/权限、payload、分块、完成码、重试/超时、清理；仅对随机字段使用审核过的关系校验 |
| G4 | 能力存在/不存在、空/满、未知/OEM/保留值、错误完成码、截断/坏长度、畸形字段、重复/乱序、丢包与迟到响应 |
| G5 | 用户/通道/payload 权限不足、认证失败、本地 ACL 拒绝；不泄露真实秘密；错误阶段和副作用必须匹配 |
| G6 | W 类在可重置模拟器比较每一步状态、重复请求、中途失败、掉线及未知结果；文件/终端/daemon 也比较清理和残留状态 |
| G7 | 各适用平台/接口/固件组合；每个有硬件语义的组最终需另行授权的真实环境证据。合成通过和硬件通过分开记录 |

## 命令功能族 / Commands

源码链接使用固定提交；功能族清单来自分发器、配置表和手册交叉检查。列表覆盖审查组，**不是声称所有参数边界已穷尽**。
`help` 和每个入口无参数/错误参数的默认行为统一由 G1 纳入。写入分支只能在 P4 或之后、限制解除后实施。

| ID / 入口 | 子命令及功能组 | 当前 moonipmi 差距 | 专项验收 | 资源 / 阶段 |
|---|---|---|---|---|
| C01 `raw` [源码][raw] | 任意 netfn/cmd/data，目标 LUN/地址，响应与完成码 | P：离线 `encode_request`，无通用发送 API/CLI | 全字节输入、边界长度、响应 hex、专用超时/尝试次数；读取与写入分别建例 | R/W；P2/P4；K03–K05 |
| C02 `i2c` [源码][raw] | bus/channel、public、地址、读长度和写数据的 Master Write-Read | N | 总线选择、读写组合、长度、NACK/错误、输出；不能把带写前缀的读取当成无副作用 | R/W、I2C 目标；P3/P4 |
| C03 `spd` [源码][raw] | I2C SPD 读取及内存信息解释 | N | 各被参考识别的 SPD 类型/字段、缺失/截断、输出和总线失败 | R、SPD fixture/硬件；P3/P7 |
| C04 `lan` [源码][lanp] | print/printconf；set 的 IP/netmask/MAC/gateway/ARP/VLAN/auth/access/user/password/SNMP/alert/cipher_privs/bad_pass_thresh；alert print/set；stats get/clear | P/D：已有不清零统计、类型化 IPv4 子集、print 全部 21 参数块、告警读取/枚举/发现及只读 print/printconf/stats/alert CLI，已对齐已定义文本、部分输出和完成行为；不安全短尾部仍有差异，写入/清零及其他 LAN 行为缺失；[策略 SDK](LAN_POLICY.md)、[头部/ARP SDK](LAN_IPV4_HEADER_ARP.md) | 每个参数值/默认 channel、读回、设置顺序/提交、掉线后的状态、统计清除 | R/W、channel 策略；P3/P4 |
| C05 `chassis` [源码][chassis] | status/power/selftest/identify/poh/restart_cause/policy；bootparam get/set、bootdev、bootmbox | P/D：已有状态/能力/重启原因/自检/通电计数/恢复策略支持 API、启动参数原始读取/完整 Boot Flags 解码/二进制邮箱块 SDK、status/power status/selftest/policy list/restart_cause/参数 0–7 bootparam get 和显式 bootmbox 十六进制 CLI，以及全部 `00/02` 电源控制及别名；电源输出、状态、完成码和关闭行为已对齐；计数精度和长度/布局/错误/清理有差异，完整表供应/失败行为、邮箱文本/枚举及其他启动解释/CLI 仍待完成；identify 与 POH 已完成首轮，启动写入和其他控制未完成 | 位字段和可选字段；每个 power 别名；启动参数/邮箱块/持久标志、identify 时长、策略、失败中断 | R/W、通用 BMC；P3/P4 |
| C06 `power` [源码][chassis] | chassis power 快捷入口；status、on/up、off/down、cycle/reset/diag/soft/acpi | P/D：status 与全部 `00/02` 控制及别名已实现，64 次执行、32 叶项对照输出/退出/状态/读取顺序；实机权限、平台差异和其他 CLI 边界仍待验收 | 与 C05 对应调用的输出/退出/实际命令一致；不能只复用成功返回 | R/W；P2/P4 |
| C07 `event` [源码][event] | 预定义事件、sensor/event state、事件文件 | N | 所有发送模式、断言/撤销、文件语法、记录副作用、非法状态和重复发送 | W/F；P4 |
| C08 `mc` [源码][mc] | info、guid（auto/ipmi/smbios/rfc/dump）、getenables/setenables、selftest、reset cold/warm、watchdog get/set/off/reset、getsysinfo/setsysinfo | P/D：已有 Device ID/自检/全局使能/看门狗/GUID 及六项系统信息读取，info/guid/getsysinfo/getenables/watchdog get/selftest CLI；GUID 时间、System Info 文本/分块/正完成码已对齐，signed-char 与 255 字节安全边界单列；默认 IANA 数据/失败及其他控制/CLI 缺失 | GUID 模式和手册别名差异、系统信息分块/编码、全局 enables、watchdog 状态机、复位后会话 | R/W；P3/P4 |
| C09 `bmc` [源码][mc] | `mc` 的兼容别名 | P/D：已有 info/guid/getsysinfo/getenables/watchdog get/selftest CLI 别名，保留其他命令及共用默认值差异 | C08 每个叶用例以别名重跑，比较错误文本与退出码 | R/W；P2/P4 |
| C10 `sdr` [源码][sdr] | list/elist 的 all/full/compact/event/mcloc/fru/generic；type/entity/info/get/dump；fill sensors/nosat/file/range | P/D：仓库遍历、部分 Full/Compact 及受限 `sdr info`/`sdr list [all]`/`sdr list full`/`sdr list compact`/`sdr elist [all\|full\|compact]` 和按名称筛选的 `sdr type` CLI；Event-Only 短表、扩展表及 CSV 已对照，传感器读数请求为零；info 字段/特殊值/时间、本地非共享传感器 CSV 和 Full/Compact 筛选、扩展状态/实体/读数/事件行和标准定位记录的文本及 CSV 已对照，失败不输出半份清单，空仓库不执行参考重建；有界本地 entity 和按名 get 已用合成 CLI 验证部分 Compact 离散及 Full 模拟传感器；可分别离线查看 0x51 文件但不载入实时缓存。`sdr dump` 保存完整的中央仓库供离线查看，不轮询传感器。独立的单设备 `sdr device-info` 与 `sdr device-record` 仅有原生合成验证；Device SDR 发现、遍历和分片读取、共享/桥接、完整编码/类型、其他 list/elist/get/entity 和 cache/fill 未完成 | 所有记录类型/路由/共享展开、动态保留与重试、缓存/文件、填充/仓库修改；分别覆盖单条/多条/空/变化 | R/W/F；P3/P4 |
| C11 `sensor` [源码][sensor] | list/get/reading；thresh 单阈值与 lower/upper 组 | P/D：原始读数、部分线性工程值/状态、阈值设置值严格读取及受限 `sensor list`/`sensor reading` CLI；六个 readable 位、换算、默认/CSV、多名称及可恢复失败已对照；按名读取及清单/阈值显示的固定换算、显式滞回、事件开关、事件状态、传感器类型、单样本系数和显式标准 0x70 动态读数及阈值来源读取均有合成证据；单名称、本地 Full 模拟阈值或 Compact 离散传感器的文本 `sensor get` 有合成证据；标准本地 0x70 按名读数和 sensor list 均按可用样本获取系数，清单保留不可读行且动态阈值显示 na；更广的 get、非 CSV list、精度解读、OEM 换算与 thresh 写入未完成，超长响应保留严格边界 | 每个上游换算分支、单位/精度、不可用与离散值、SDR 查找、阈值 get/set 顺序/错误；支持范围按实际参考测定 | R/W；P3/P4 |
| C12 `fru` [源码][fru] | 无参数扫描、print/list/read/write；internaluse info/print/read/write；get/edit 的 OEM 多记录及 edit field；upgEkey | P/D：显式 ID、byte/word、基础区域/校验及 `fru print/list <id>` CLI，无 ID 的 `fru print` 读取内建 FRU 和本地逻辑定位记录（[电源更换回放](../examples/power_supply_replacement/README.md)）；BCD Plus/二进制十六进制/可打印和压缩 6 位 ASCII/Extra/制造时间/别名已对照，整仓与按区域读取、短读部分输出存在差异；部分电源规格及 DC 输出/负载多记录、离线镜像查看已用合成 CLI 验证；`fru read` 导出完整且经过校验的本地镜像供离线查看；跨设备发现、完整编码、其他多记录/OEM 语义和设备写入未完成 | byte/word/短读及上游分块重试；自动发现/桥接；全部区域/类型/语言；坏校验/部分结果；编辑后布局/校验和/导出 | R/W/F/V；P3/P4/P6；K08 |
| C13 `gendev` [源码][gendev] | list/read/write；Generic Device Locator 对应 EEPROM 等设备文件 | N | 定位/总线/页边界、文件长度、读写/验证失败、错误退出 | R/W/F、设备 fixture；P3/P4 |
| C14 `sel` [源码][sel] | info/list/elist/get、first/last/计数；time get/set；clear/delete/add；save/readraw/ereadraw/writeraw/interpret | P/D：有界枚举、标准元数据/阈值转换、时间分类、raw OEM 及 `sel info`/`sel list`/`sel time get` CLI；分配信息、默认/CSV、Physical Security 与时钟读数格式已对照；首尾选择、仅当前 SDR 标签、单条 get 和离线 readraw 已用合成 CLI 验证；`sel writeraw` 保存完整原始记录供离线复盘；完整离散/OEM 解释、全面 SDR 联查、其余筛选/文件模式、时钟与日志修改未完成，一致性检查与部分输出策略有差异 | 全事件/OEM 解释、SDR 联查、ID/时间/时区、仓库变化、溢出/清除/删除；区分 `writeraw` 导出文件与 BMC 写入 | R/W/F/V；P3/P4/P6 |
| C15 `pef` [源码][pef] | capabilities/event/info/status/timer/pet；filter/policy 的 list/enable/disable/create/delete | N | 过滤器/策略位图、目标/告警发送、timer、删除/禁用与错误；PET 实际副作用在模拟接收端记录 | R/W、PEF/PET fixture；P3/P4 |
| C16 `sol` [源码][sol] | info/set、payload enable/disable/status、activate/deactivate、looptest、keepalive 选项 | N | 配置/权限、payload 传输、ACK/重传/流控、断连、escape/break、raw tty 恢复、keepalive 和 looptest | R/W/T、PTY+SOL peer；P3/P5 |
| C17 `tsol` [源码][tsol] | Tyan IPMI 1.5 SOL；IP/port、ro/rw、rows/cols、altterm | N | 目标/端口、只读与输入、终端大小/转义、启动/停止、丢包和退出恢复 | W/T/V、Tyan fixture；P5/P7 |
| C18 `isol` [源码][isol] | Intel IPMI 1.5 SOL info/set/activate | N | 配置字段、legacy session、终端数据、逃逸字符/关闭、接口不支持时的参考结果 | R/W/T/V；P3/P5 |
| C19 `user` [源码][user] | summary/list、test、set name/password/priv、enable/disable | P/D：已有计数/权限/名字及两种扫描规则，新增 `user summary`/`user list` CLI；可打印 ASCII、文本/CSV、动态计数及请求序列已对照，控制/非 ASCII 和失败后部分输出有差异；test 与写入缺失 | ID/channel 边界、16/20 字节密码、禁用/权限矩阵、密码测试与设置区别、部分失败后状态 | R/W、合成用户；P3/P4 |
| C20 `channel` [源码][channel] | authcap/info/getaccess/setaccess/getciphers ipmi/sol | P/D：已有信息/通道策略/套件列表/逐用户权限/authcap API，新增 `channel authcap`、`channel info`、`channel getaccess`、`channel getciphers ipmi\|sol` CLI；能力/信息/权限/分页、文本/CSV、前 12 条显示和读取序列已对照，authcap 完成码回退已对齐；控制/写入缺失，多未知算法别名、畸形前缀、严格长度及部分输出有差异 | 每个 channel、访问位/持久性、分页密码套件、权限拒绝和非法 payload；设置后实际权限 | R/W；P3/P4 |
| C21 `session` [源码][session] | info active/all/id/handle | P/D：已有当前/ID/句柄/槽位读取及有界枚举，新增 `session info active/all/id/handle` CLI；有效布局、文本/CSV、动态 slot 和 handle 低 8 位截断已对照；PPP 端口、非法长度及部分输出有差异，其他传输与实机未验证 | 活跃/缺失/多个 session、地址字段、ID/handle 选择、短响应与限制 | R；P3 |
| C22 `dcmi` [源码][dcmi] | discover/oob_discover、sensors、asset_tag/set_asset_tag、get/set_mc_id_string、get_temp_reading、get/set_conf_param、thermalpolicy get/set；power reading/get_limit/set_limit/activate/deactivate | P/D：严格解码能力选择器 1–5，`dcmi discover` 按参考读取 1–4，支持三实体带符号温度与 `dcmi get_temp_reading`。已对照正常文本/`-c`、完成码跳过、分页和请求序列。`dcmi asset_tag` 与 SDK 分块读取最多 63 字节并保留编码完成码。`dcmi get_mc_id_string` 与 SDK 有界读取控制器报告的名称。`dcmi power reading` 直读模式 01 整机输入功率，SDK 可解码同模式的保存请求与回复。坏长度、总数变化和部分输出有差异。其余命令尚缺。 | 能力页/温度实体、字符串分块、功率限制动作/采样、DHCP 配置、Ping/Pong；每个表驱动参数独立建例 | R/W/V、DCMI peer；P3/P6 |
| C23 `nm` [源码][dcmi] | discover/capability/control；policy add/get/remove/limiting；statistics、power range、suspend、reset、alert、threshold | N | domain/policy ID、trigger、volatile/cores_off、统计模式、阈值和暂停数组、告警目标/删除/重置；按实际版本能力 | R/W/V、Intel NM；P3/P6 |
| C24 `sunoem` [源码][sunoem] | cli（含 force/wait）、led/sbled、sshkey set/del、ping/version/nacname/getval/setval/getfile/getbehavior | N | 属性/传感器映射、交互 CLI、LED 组、文件传输、SSH key 分块、版本能力与厂商错误 | R/W/F/T/V；P3/P6 |
| C25 `kontronoem` [源码][kontronoem] | setsn/setmfgdate/nextboot | N | 自动生成/写入 FRU 标识、制造日期和启动设备、返回状态与失败；不用生产序列号 | W/V、Kontron；P6 |
| C26 `picmg` [源码][picmg] | properties/addrinfo/busres summary/frucontrol/activate/deactivate/policy；portstate/amcportstate、LED、power、clk 的查询/设置与过滤 | N | ATCA/AMC/FRU 路由、链路端口/时钟、granted/denied/all、颜色/功率/激活锁；每种扩展能力与失败 | R/W/V、PICMG；P3/P6 |
| C27 `fwum` [源码][fwum] | info/status/download/upgrade/rollback/tracelog | N | 镜像校验/分块/序号/重试、升级状态/回滚、通信失败点和恢复；需要合法镜像与可恢复目标 | R/W/F/V、Kontron；P6 |
| C28 `firewall` [源码][firewall] | info/enable/disable/reset；channel/lun/netfn/command/subfn/force | N | 所有掩码层级、支持/可配置位、受保护命令、force 和部分设置；不能只验证输出 | R/W；P3/P4 |
| C29 `delloem` [源码][delloem] | lcd、mac、lan、setled、powermonitor、vFlash；对应 mode/line/status、LOM/failover、统计/预算/powercap 等子项 | N | 每个 Dell 代际能力、NIC/屏幕/驱动灯、功率单位/统计清除、预算、vFlash 卡；不把厂商未知记录算支持 | R/W/V、Dell；P3/P6 |
| C30 `shell` [源码][shell] | readline 条件入口；交互/history、TAB 插入、命令分发、help/?、quit/exit | N | 有/无 readline 构建、PTY 编辑/引号、keepalive、错误后会话、EOF/信号/history 与凭据处理；参考禁用命令补全，不能擅自添加后算一致 | T/R/W；P2/P5；K06 |
| C31 `exec` [源码][shell] | 文件中的命令序列 | N | 注释、空行、长度/分词、读文件失败、命令失败是否继续、最后退出码、运行变量和会话复用 | F/R/W；P2/P5 |
| C32 `set` [源码][shell] | host/hostname、user/username、pass/password、privlvl/authtype/localaddr/targetaddr/port/csv/verbose 运行变量 | N | 每个字段/别名、缺失/错误值、后续命令生效时机、重连/会话边界 | T/R/W；P2/P5 |
| C33 `echo` [源码][shell] | 脚本回显、空参数/多参数 | N | 分隔符/换行/空字符串及退出码；虽无帮助描述也不可遗漏 | F/T；P2 |
| C34 `hpm` [源码][hpm] | check；upgrade 的 component/activate/force/debug；compare 的 component/debug；activate/norollback；targetcap/compprop/abort/upgstatus/rollback/rollbackstatus/selftestresult | N | HPM.1 镜像/组件、上传与激活阶段、进度/重试/回滚、中止/断连；手册 `download`/`all` 与分发器差异也需实测 | R/W/F/V、PICMG HPM；P6 |
| C35 `ekanalyzer` [源码][ekanalyzer] | FRU 文件 frushow、print carrier/power/all、summary match/unmatch/all | N | 各文件角色、拓扑/链接配对、电源预算、截断/坏 FRU、输出顺序与错误；离线输出也要完整一致 | F/V 数据格式；P3 |
| C36 `ime` [源码][ime] | info/update/rollback | N | Intel ME 镜像和状态/升级模式、分块、失败恢复、回滚、硬件版本限制 | R/W/F/V、Intel ME；P6 |
| C37 `vita` [源码][vita] | properties/frucontrol/addrinfo/activate/deactivate/policy get/set/LED prop/cap/get/set | N | VITA 46.11 group/FRU/site、策略掩码、LED 与激活、副作用和不支持完成码 | R/W/V；P3/P6 |
| C38 `lan6` [源码][lan6] | print/save/set（nolock）/lock/commit/discard；support/enables/traffic_class/static_hops/flow_label/status/地址/DUID/DHCPv6/router 配置表 | P。`lan6 print <channel>` 支持 `support`、`enables`、`traffic_class`、`static_hops`、`flow_label`、`status`、`static_addr <index>` 和 `dynamic_addr <index>`，读取参数 50、51、52、53、54、55、56 和 59 | 能力位、配置模式和头部数值、IPv6 地址容量上限、单条地址记录和完成码错误。其余参数、枚举和 block selector 仍待覆盖 | R/W/F；P3/P4 |
| C39 `help` [源码][main] | 通用 help、命令目录及未知命令 | N | 条件命令、隐藏描述/别名、空命令、stdout/stderr/退出码；不能按手册示例硬编码清单 | F；P2 |

## 接口与平台 / Interfaces

所有接口均需覆盖正常往返、发送/接收尺寸、超时/取消、拒绝访问、断开和资源释放；再跑其适用命令/权限集合。
接口名一致不代表实现已移植；编译可用性和可用硬件分别登记。

| ID / `-I` | 固定源码 | 平台/依赖及专项验收 | 当前 / 阶段 |
|---|---|---|---|
| T01 `bmc` | [bmc][tbmc] | Solaris BMC 驱动；STREAMS/ABI、设备路径、权限与响应完成码 | N + 环境待提供；P2/P7 |
| T02 `dbus` | [dbus][tdbus] | OpenBMC D-Bus/libsystemd；服务名/方法、类型签名、错误映射与策略拒绝 | N + 环境待提供；P2/P7 |
| T03 `dummy` | [dummy][tdummy] | Linux DummyIPMI、本地模拟 socket 的真实协议和生命周期；不是现有 UDP fixture 的别名 | N；P1/P2 |
| T04 `free` | [free][tfree] | libfreeipmi、受支持系统驱动/设备；库版本分支、自动探测和失败映射 | N + 依赖/设备待提供；P2/P7 |
| T05 `imb` | [imb][timb] | Intel IMB 驱动/设备 ABI；请求/接收/超时及权限 | N + 环境待提供；P2/P7 |
| T06 `lan` | [lan][tlan] | IPMI 1.5/RMCP、auth capabilities、激活/认证类型、ASF、桥接、序号/重试、OEM quirks | N + K01/K04；P2/P7 |
| T07 `lanplus` | [lanplus][tlanplus] | RMCP+、套件映射 0..17 的实际支持/失败、自动选择、Kg/权限、SOL、桥接、缓存/重试/大小调整 | P/D：仅 suite 17/User 及显式 Chassis `00/02` 与 `00/04`；P2/P5/P7；K01–K04 |
| T08 `lipmi` | [lipmi][tlipmi] | Solaris 9 LIPMI 头文件/驱动、旧 ABI 和错误路径 | N + 环境待提供；P2/P7 |
| T09 `open` | [open][topen] | Linux OpenIPMI 及源码内 FreeBSD 分支；多个设备、ioctl、异步事件、桥接差别 | N + OS/设备待提供；P2/P5/P7 |
| T10 `serial-basic` | [serial basic][tserialbasic] | POSIX tty、Basic framing/escaping、校验、波特率/系统接口模式、终端恢复 | N + 串口 peer；P2/P7 |
| T11 `serial-terminal` | [serial terminal][tserialterminal] | POSIX tty、Terminal 编码/行边界、分片、波特率/系统接口模式与恢复 | N + 串口 peer；P2/P7 |
| T12 `usb` | [usb][tusb] | AMI OEM USB 接口、系统驱动/设备、请求封装/轮询、文件权限与断连 | N + AMI 环境待提供；P2/P7 |

## 全局选项 / CLI options

选项全集以 [OPTION_STRING 与分支][main]为准；同时覆盖全选项与受限构建。
每个字段必须比较命令行、环境、文件、默认值及重复指定的优先级；“库可由调用方自行处理”不算 CLI 功能完成。

| ID | 选项集合 | 专项验收及当前差距 | 阶段 / 冲突 |
|---|---|---|---|
| O01 | `-h -V` | P：已有本地 CLI 帮助/moonipmi 版本；参考帮助/身份/完整目录未完成 | P2；K10 |
| O02 | `-I -d -D` | P/D：受限 CLI 仅接受 lanplus；参考默认值/其他接口/device/tty/baud/system 缺失 | P2/P7；K09 |
| O03 | `-H -p -4 -6` | P：CLI 已接单主机解析及端口/默认 623；仅实测 localhost IPv4，完整 DNS/IP 家族/无效/特殊地址验收仍缺 | P2；K07 |
| O04 | `-U -P -a -E -f` | P/D：CLI 已有 `-U/-E`、环境优先级及非空 UTF-8 长度限制；prompt/文件/argv 源及隐藏缺失 | P2；K01/K06 |
| O05 | `-L -A` | P/D：固定 User，补各角色/默认 Administrator、`+` lookup、IPMI 1.5 auth 类型 | P2；K01/K02 |
| O06 | `-C -k -K -y -Y` | P/D：只有 suite 17；套件显式/自动选择、Kg 文本/hex/环境/prompt、无效输入 | P2；K01 |
| O07 | `-t -T -b -B -l -m` | N：单/双桥接、目标/中继 channel/地址/LUN、默认值及强制权限 | P2；K02/K07 |
| O08 | `-N -R -z` | P/D：CLI 单次交换 1..60 秒、只接受 `-R 1`；保留整体限制/不重试；参考零/默认值/重试/覆盖/大小行为未完成 | P2；K04 |
| O09 | `-v -c` | P：统计 CLI 按参考忽略 `-c`；其他命令 CSV、详细程度、错误、精度及报文日志未完成 | P2/P3；K06/K10 |
| O10 | `-S` | N：SDR cache 文件加载/验证、在线缺失/陈旧缓存、查找及读数影响 | P3；K08/K09 |
| O11 | `-O` | N：OEM SEL 描述文件、语法/查找/优先级和解析错误 | P3/P6；K08/K09 |
| O12 | `-o -g -s` | N：8 个 OEM profiles、list/help、废弃快捷选项、厂商路径中的协议变化 | P2/P6；K01/K09 |
| O13 | `-e` | N：SOL 逃逸字符、重复字符、无 TTY 和 shell/SSH 嵌套情形 | P5 |
| O14 | `-Z` | N：UTC/本地时间、timestamp sentinel、DST、无效时间及多命令输出 | P3；K08/K10 |

## 独立守护程序与横切行为 / Daemon and cross-cutting behavior

| ID | 范围及来源 | 当前差距与专项验收 | 资源 / 阶段 |
|---|---|---|---|
| D01 | `ipmievd open` [源码][evd] | N：OpenIPMI 异步事件、事件接收配置、消息解析/去重与丢失；验证所有设置副作用 | L/R/W、驱动事件源；P5/P7 |
| D02 | `ipmievd sel` [源码][evd] | N：轮询周期、初次基线、仓库清空/轮换/溢出、重复与失败重连、SDR 解释 | R/W、事件 fixture；P5/P7 |
| D03 | daemon/nodaemon/pidfile/timeout、信号和日志 [手册][evdman] | N：daemonize、PID 生命周期、syslog facility/stderr、权限、重复启动和异常退出 | L/F、隔离进程环境；P5 |
| X01 | 已认证报文相关性与校验 | D：[既有 24 项对照](COMPARISON.md)已显示 responder/netfn/LUN/checksum 差异；扩展到其他接口/全部边界 | P1/P2；K03 |
| X02 | RAKP/HMAC/AES、会话 ID/序号/重放/padding | P/U：已有正负测试不是完整差分；逐种算法/身份字段/随机关联/错误阶段与参考对照 | P2；K01/K03 |
| X03 | deadline/retry/backoff/取消/close/abort、并发和会话复用 | D：无重试及本地 abort 与参考关闭/等待不同；故障注入每个 exchange/多块操作、资源回收及总用时 | P2/P5；K04 |
| X04 | 完成码、失败退出、部分结果、缺失能力 | P/D：系统信息错误零退出、通道信息部分文本和套件列表前缀有差异；typed 错误不等于 CLI 错误；逐命令比输出/退出/继续或中止，未知/OEM 完成码也覆盖 | P2–P6 |
| X05 | 文本、数字、时间、二进制导出 | P/D：套件数量/未知标签、GUID 时间及系统信息文本/长度有差异，通电分钟精确 API 与参考 float 显示有差异；扩展到编码、厂商名、单位/精度、排序、空记录与 locale/DST，保留差异不跳过 | P3；K08/K10 |
| X06 | OEM 自动识别与 profiles [源码][oem] | N：supermicro/intelwv2/intelplus/icts/ibm/i82571spt/kontron/quanta；厂商/产品 ID 分支和 IBM 数据文件、PICMG/VITA 自动发现 | V；P2/P6 |
| X07 | 配套文件/脚本与安装 [目录][contrib] | P/D：邮箱 CLI 已有 enterprise-numbers 解析/查询及用户/系统路径搜索，仅合成数据验收；完整表供应/再分发/安装和失败行为、OEM maps、manpages、服务、bmclanconf、bmc-snmp-proxy、exchange-bmc-os-info、collect/log/RRD/web 契约仍缺 | F/R/W、shell/SNMP/RRD 隔离环境；P3–P7 |
| X08 | 加密/驱动/运行依赖与构建变体 [配置][configure] | P/U：native/OpenSSL 3 不能代表 upstream 的 libcrypto/internal MD5、readline、FreeIPMI、libsystemd 组合；冻结支持/失败 profile | P1/P2/P7；K09 |
| X09 | CLI 信号、TTY、流水线/重定向、批处理 | N：SIGINT/EOF、broken pipe、进程退出码、提示/历史/终端恢复和会话关闭 | T/F；P2/P5；K06 |
| X10 | 文件读取安全/权限/符号链接/覆盖行为 | N：`ENABLE_FILE_SECURITY` 两种构建、缺失/不可读文件和长度/格式、缓存/脚本/镜像导入导出；上游缺陷另列阻塞 | F；P1/P3/P6；K09/K10 |
| X11 | 分块、长度协商、仓库保留与变化 | P/D：系统信息边界/元数据检查有差异，现有 FRU 固定 16-byte、有界读取和 SEL 变化拒绝；验证参考自适应大小/重试/部分读取与总量行为 | P3；K04/K08 |
| X12 | 平台/设备能力/角色组合 | U：目前仅两个平台的子集 CI；逐个 T 行与计划资源表实证，记录设备型号/固件/channel/角色；无资源不能 PASS | P7 |
| X13 | 手册/help/源码差异与不稳定行为 | U：例如套件默认选择、HPM download、GUID 拼写、未展示子命令；P1 保存实际参考输出，逐个裁决，不把猜测写成能力 | P1；K10 |

## 已执行的 P1 叶项种子

[参考构建及叶项证据](IPMITOOL_REFERENCE.md)记录 71 个参考状态（70 已观察、1 构建阻塞），以及 62 次诊断执行中的 24 项差分映射。脚本输出稳定叶 ID、stdout/stderr/退出码及 trace。这些仅为部分 G1/语义种子，上述所有功能族状态保持不变；其他子命令、参数、权限、构建和错误路径仍待展开。

## 已实现的管理状态读取

[四个实际客户端 API](MANAGEMENT.md)补齐自检结果、全局使能、看门狗状态和累计通电计数。报告在 127 次执行中记录 56 项输出映射、8 项完成码错误映射、11 项仅 moonipmi 的长度检查及 1 项显示精度差异。`C05.poh.unit-1-count-16777217` 保留准确原始/API 分钟值，参考显示少一分钟（K10 待决定）；自检映射保留 MC/机箱的不同输出与退出码。C05/C08 仍为部分实现，不宣称完整 CLI、默认值、权限或硬件一致。

## 已实现的 GUID 与系统信息读取

[身份 API](IDENTITY.md)保留 180 次 SDK 执行、94 个叶项；实际 `mc`/`bmc` 身份 CLI 每平台新增 197 次执行、99 个叶项：97 项完整 stdout/stderr/退出/读取一致，1 项 signed-char length-128 差异及 1 项 length-255 安全边界。GUID uint32/SEL 时间与 System Info 分块/文本/正完成码已有直接 CLI 对照。C08 和其他功能族仍为部分实现，其他 K08/K10 工作及 POH 精度、认证默认值不变。

## 已实现的通道读取

[通道信息、活动/持久访问策略及套件列表 API](CHANNEL.md)新增 178 次执行、108 个叶项：61 项输出映射、2 项 raw、9 项拒绝、10 项本库边界及 26 项保留差异。参考记录数限制、共享未知标签、解析前缀及通道信息部分输出仍有差异。后续[用户批次](USERS.md)已新增逐用户 `channel getaccess` 读取，现有[认证能力查询](NETWORK_STATUS.md)保留回退/长度差异，读取套件声明不等于实现协商或 SOL。详见[统一裁决汇总](PARITY_DECISIONS.md)，不宣称 C20 或完整功能族通过。

## 已实现的用户读取

[四个用户 API](USERS.md)新增权限/计数、固定字段名字、单用户记录及两种参考上限规则的有界扫描。174 次执行、104 个叶项包含 57 项输出映射、5 项 raw、12 项拒绝、15 项本库边界、12 项部分输出差异和 3 项未转义名字观察。C19/C20 仍部分实现/有差异，写入、密码测试、完整 CLI 和真实权限/硬件证据仍缺失；K04/K06/K08 显示、部分结果及清理决策继续保留在[汇总](PARITY_DECISIONS.md)。

## 已实现的会话信息读取

[会话信息及有界枚举](SESSIONS.md)新增 283 次执行、186 个叶项：116 项输出映射、2 项 raw、12 项拒绝映射、12 项本库边界、43 项差异及一项参考单侧句柄截断观察。已验证选择器、LAN/串口布局、变化的槽位计数、完成码例外和时限。PPP 端口偏移、坏长度接受和部分输出继续列入[裁决汇总](PARITY_DECISIONS.md)；直接 CLI 已对齐句柄截断，C21 保持部分实现/存在差异，不宣称完整 CLI、其他传输或实机一致。

## 已实现的网络状态读取

[认证能力与不清零 LAN 统计](NETWORK_STATUS.md)新增 291 次执行、158 个叶项：105 项输出映射、6 项 raw、18 项拒绝映射、17 项本库边界、8 项差异及 4 项短响应观察。已验证能力掩码、认证权限不变、显式查询模式、LAN 预检查顺序、计数、坏响应和时限。查询回退及长度接受仍待裁决，C04/C20 继续部分实现/有差异；自动通道发现、完整 LAN 配置/告警、控制、完整 CLI 与实机语义仍缺失。

## LAN 及只读 CLI 的合成验证

| 范围 | 合成验证内容 |
|---|---|
| [选定 LAN IPv4](LAN_IPV4.md) | 独立字段及有界的地址、网关和 VLAN 读取 |
| [LAN 参数采集](LAN_CONFIGURATION.md) | 依序采集 21 项原始参数 |
| [机箱与 SEL 字段](DIAGNOSTICS.md) | 机箱能力、重启原因、SEL 头和原始记录 |
| [LAN 告警](LAN_ALERTS.md) | 目的地计数、单项读取及有界枚举 |
| [LAN 通道发现](LAN_DISCOVERY.md) | 首个 LAN 的发现及配置、告警和统计的自动读取 |
| [LAN 与 MC 状态 CLI](CLI.md) | LAN 统计和告警、MC 使能和看门狗及数值参数检查 |
| [已有自检结果 CLI](SELFTEST_CLI.md) | 机箱与 MC 的输出、完成码和退出行为 |
| [机箱状态 CLI](CHASSIS_CLI.md) | 机箱状态及两种电源状态入口 |
| [恢复策略支持查询](POWER_RESTORE_POLICIES.md) | 以固定 NO_CHANGE 查询列出支持的策略 |
| [重启原因 CLI](RESTART_CAUSE_CLI.md) | 已存的重启原因及已知和保留值标签 |
| [启动参数 API](BOOT_OPTIONS.md) | 启动参数原始读取和五字节 Boot Flags 解码 |
| [Boot Flags CLI](BOOT_FLAGS_CLI.md) | 参数 5 和可选 set 选择器 |
| [启动状态 CLI](BOOT_STATE_CLI.md) | 参数 0–4 的状态、分区、清除及确认字段 |
| [启动发起者信息 CLI](BOOT_INITIATOR_CLI.md) | 参数 6 的通道、无符号会话号及时间显示 |
| [启动邮箱 API](BOOT_MAILBOX.md) | 显式读取块内容及零号块 IANA 数值 |
| [启动邮箱十六进制 CLI](BOOT_MAILBOX_CLI.md) | 参数 7 及显式邮箱块输出 |
| [IANA 名称](IANA_NAMES.md) | 配置路径查找及合成注册表变体 |
| [MC 身份 CLI](MC_INFO_CLI.md) | Device ID 输出、IANA 名称查找及固定的 OEM 产品表 |
| [LAN 套件与锁定策略](LAN_POLICY.md) | 计数 ID、固定套件权限半字节及阈值和时限 |
| [LAN IPv4 头与 ARP](LAN_IPV4_HEADER_ARP.md) | 参数 7、10、11、精确间隔及选定文本 |

各页面列有复现命令或检查器以及保留差异。只读 `lan print`/`printconf` CLI 已覆盖配置状态、认证、
SNMP 字节、布局、部分输出、退出和预期关闭行为；不安全短尾部、完整 IANA 注册表供应与失败处理、
Operator 实机权限、更多平台参考构建及完整命令族兼容性仍待验收。

## 后续叶用例示例 / Reviewable test records

以下为待实施的验收设计，不是本轮运行结果；每项都要按 G0–G7 留存证据。

| 建议叶 ID | 输入/故障 | 必须比较的结果 | 当前状态 |
|---|---|---|---|
| C12.print.word.short-count | 同一 word-access FRU，设备返回有效短读 | offset/count 单位、进度、全部区域输出、后续请求/重试和关闭；现有 fixture 可扩充，不能只看字段集合 | PARTIAL |
| C14.elist.oem.relative-time | 混合标准/OEM SEL、相对/未指定时间、SDR 缺项 | 顺序、时间文本、OEM 描述、stderr/exit、额外 SDR 请求和空结果语义 | PARTIAL。已对照含未指定触发读数的[混合文本与 CSV](DIAGNOSTICS.md)。 |
| C10.fill.file.mid-failure | 可重置仓库，写入第 N 块失败 | 失败前后记录、保留/清除/提交状态、重试次数、已写部分、退出；不假定回滚 | NOT_IMPLEMENTED；当前禁止开发 |
| T07.auto-cipher.no-17 | 隔离 peer 仅报告 suite 3，另测能力查询失败 | 参考的套件选择/回退、握手与错误；本库是否改变策略须先裁决 K01 | BLOCKED_DECISION |
| X01.response.checksum | 有效 HMAC、故意错误 IPMI checksum | 接受/拒绝、是否继续等待、输出和关闭；现有差异原样登记 | DIVERGENT |
| O04.password.sources | 合成 env/file/argv/prompt 组合及空值 | 优先级、prompt/TTY、长度、错误和可观察日志；只使用公开合成秘密 | NOT_IMPLEMENTED |
| D02.poll.sel-cleared | 模拟事件仓库轮询中清空、增加、ID 重用 | 漏报/重报、syslog 内容与周期、恢复策略和清理 | NOT_IMPLEMENTED |
| C34.upgrade.interrupted | 合法合成 HPM 镜像，上传/激活不同点断连 | 已接受组件、升级状态、重试/查询、失败与回滚行为；未来硬件必须可恢复且另获授权 | NOT_IMPLEMENTED；当前禁止开发 |

每个叶项实际提交结果时还须增加 reference/implementation commit、profile、执行日期、证据路径、差异及审核人字段。
本矩阵仅提交计划，不将未来设计填成已通过；全量结论由[完成条件](IPMITOOL_PARITY_PLAN.md)约束。

[raw]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_raw.c
[lanp]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp.c
[chassis]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c
[event]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_event.c
[mc]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_mc.c
[sdr]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sdr.c
[sensor]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sensor.c
[fru]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_fru.c
[gendev]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_gendev.c
[sel]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sel.c
[pef]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_pef.c
[sol]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sol.c
[tsol]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_tsol.c
[isol]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_isol.c
[user]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_user.c
[channel]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_channel.c
[session]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_session.c
[dcmi]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_dcmi.c
[sunoem]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_sunoem.c
[kontronoem]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_kontronoem.c
[picmg]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_picmg.c
[fwum]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_fwum.c
[firewall]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_firewall.c
[delloem]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_delloem.c
[shell]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/ipmishell.c
[hpm]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_hpmfwupg.c
[ekanalyzer]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_ekanalyzer.c
[ime]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_ime.c
[vita]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_vita.c
[lan6]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_lanp6.c
[main]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_main.c
[evd]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/ipmievd.c
[evdman]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/doc/ipmievd.8.in
[oem]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_oem.c
[contrib]: https://github.com/ipmitool/ipmitool/tree/19d78782d795d0cf4ceefe655f616210c9143e62/contrib
[configure]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/configure.ac
[tbmc]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/bmc/bmc.c
[tdbus]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/dbus/dbus.c
[tdummy]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/dummy/dummy.c
[tfree]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/free/free.c
[timb]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/imb/imb.c
[tlan]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/lan/lan.c
[tlanplus]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/lanplus/lanplus.c
[tlipmi]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/lipmi/lipmi.c
[topen]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/open/open.c
[tserialbasic]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/serial/serial_basic.c
[tserialterminal]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/serial/serial_terminal.c
[tusb]: https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/src/plugins/usb/usb.c
