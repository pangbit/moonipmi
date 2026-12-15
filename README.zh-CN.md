# moonipmi

[English](README.md)

面向 MoonBit native 应用的实验性 IPMI 2.0 / RMCP+ 管理客户端，
提供类型化读取及显式机箱电源控制。
协议与会话逻辑使用 MoonBit；薄 C 适配层调用 OpenSSL 3 提供 HMAC-SHA256、
原始 AES-CBC、常量时间比较和安全随机数。

**当前是经过测试的早期子集，不是完整 IPMI 实现。** 旧工具链通过了 Linux 和 macOS 的原生构建及合成回环 BMC 的只读交互。CI 固定 RC1，并在两个平台配置了[离线审阅检查](docs/QUICKSTART.md#offline-review)。
未测试真实硬件 BMC，未经过安全审计。仅用于明确授权的系统和隔离管理网络。

## 快速入门

- 在新模块中安装已发布的 `0.2.0` SDK 并运行离线示例。[原生 SDK 快速入门](docs/QUICKSTART.md)。
- 从 Mooncakes 0.2.0 ZIP 或当前源码打出的包运行离线示例、查看 CLI 帮助。[本地包快速入门](docs/QUICKSTART.md#local-package)。
- 用两条只读命令核对电源的原件、空槽和更换件。保存数据示例分别呈现明确缺席、在位传感器读不到和 FRU 读取失败。[离线资产盘点示例](examples/power_supply_replacement/README.md)。
- 构建当前 Git 源码并体验合成 BMC。[只读 CLI 演示](docs/DEMO.md)。

## 范围

下列条目描述当前实现。项目的[长期协议目标](docs/IPMITOOL_PARITY_PLAN.md#协议符合性目标)是满足
IPMI v2.0 Rev. 1.1（含 E7 勘误）对主机端系统管理软件（SMS）和远程管理客户端的全部适用要求。
与 ipmitool 的行为对齐是另一个目标。

- **仅套件 17**：RAKP-HMAC-SHA256 / HMAC-SHA256-128 / AES-CBC-128。
- User 权限，校验 RAKP2 与 RAKP4；禁止匿名认证和降级。
- **先认证报文再解密**，校验会话、响应者、LUN/netfn、命令/序号、校验和、长度、padding 及递增接收序号。
  与 ipmitool 1.8.19 一致，不要求响应请求者地址回显 `0x81`。
- 连接单一 UDP 对端，同一会话只允许一个在途请求；每次交换有超时，不自动重试；支持关闭与本地立即中止。
  IPv4 对端使用普通 IPv4 地址，不接受 IPv4-mapped IPv6 表示。
- 类型化设备标识、机箱状态和传感器原始读数。
- 已有自检结果、全局使能、看门狗状态及累计通电计数读取，保留准确计数单位，见 [管理状态读取](docs/MANAGEMENT.md)。
- 设备 GUID 显式/自动编码及六项系统信息字符串有界读取；`mc`/`bmc` 的 `guid` 和 `getsysinfo`
  对齐参考文本及已定义失败行为，signed-char 与缓冲区溢出边界单独保留，见 [身份信息读取](docs/IDENTITY.md)。
- 通道信息、活动/持久通道策略及有界 IPMI/SOL 套件列表读取，不启用算法或载荷；
  `channel info` 与 `channel getciphers` CLI 对齐参考文本/CSV 和前 12 条显示，
  SDK 保留完整结果，见 [通道读取](docs/CHANNEL.md)。
- 逐用户权限/计数、无损 16 字节名字及支持两种参考扫描规则的有界枚举；
  `user summary`、`user list` 与 `channel getaccess` CLI 为可打印 ASCII 名字提供参考文本/CSV
  和一致的读取序列，见 [用户读取](docs/USERS.md)。
- 当前/ID/句柄/槽位会话信息及有界枚举，解释 LAN/串口布局并保留参考差异；
  `session info active/all/id/handle` CLI 为有效布局提供参考文本/CSV 和 handle 低 8 位截断，
  见 [会话读取](docs/SESSIONS.md)。
- 严格 DCMI 能力解码及带符号 inlet/CPU/baseboard 温度读取；`dcmi discover` 与
  `dcmi get_temp_reading` CLI 对齐已定义参考文本、完成码诊断和请求序列，保留有界采集及
  明确的畸形响应差异，见 [DCMI 读取](docs/DCMI.md)。
- 通道认证能力查询及不清零的 LAN 统计，不改变会话安全策略；`channel authcap` CLI 对齐参考文本和
  完成码触发的一次回退，SDK 默认仍为单次查询，见 [网络状态读取](docs/NETWORK_STATUS.md)。
- 选定 IPv4 地址/来源、掩码、MAC、网关及 VLAN 读取，保留各参数修订/错误及组合时限，见 [LAN IPv4 读取](docs/LAN_IPV4.md)。
- 读取已配置的 IPv4 头和 ARP 设置，保留精确的毫秒间隔和原始字段。[LAN IPv4 头和 ARP 读取](docs/LAN_IPV4_HEADER_ARP.md)。
- [类型化 LAN 套件/锁定策略读取](docs/LAN_POLICY.md)解码计数 ID、15 项固定套件权限及阈值/时间，
  保留原始字段；独立读取不访问 SNMP，CLI 已提供 `lan print`。
- 单项或有界组合采集 `lan print` 的全部 21 项参数，保留 SNMP/ARP/认证/套件策略等原始值；
  只读 `lan print`/`printconf` CLI 按参考顺序输出字段，区分两次通道检查的失败阶段，
  并报告自动选通道时跳过的通道所返回的权限拒绝。无法安全解码的短字段会明确报错。
  见 [LAN 配置采集](docs/LAN_CONFIGURATION.md)。
- LAN 告警目的地编号范围、单项读取和有界枚举，解释确认/重试及 IPv4/MAC 字段，保留失败项，见 [LAN 告警读取](docs/LAN_ALERTS.md)。
- 在已连接 BMC 内自动选择 LAN 通道，衔接完整参数采集、告警枚举和不清零统计，见 [LAN 通道发现](docs/LAN_DISCOVERY.md)。
- 机箱能力/重启原因、有界基础 FRU 清单与 SEL 记录，限制总量与整体时长。SEL 信息保留所有版本字节，
  已知重启原因文字与 ipmitool 1.8.19 一致；受限 `fru print/list <id>`、`sel info` 与 `sel list`
  CLI 提供参考文本/CSV 和只读分配信息，见 [只读诊断](docs/DIAGNOSTICS.md)。
- 有界 SDR 仓库遍历、Full/Compact 记录、支持的固定公式工程值、阈值/离散状态及单位，
  并提供面向本地传感器的受限 `sdr info`、`sdr list [all]`、`sensor list` 与
  `sensor reading`；`sensor list` 读取可用阈值设置值，`sensor get` 查看一个支持的同名 Full
  或 Compact 记录。选定的标准 `0x70` 动态读数和阈值需显式调用并使用对应值的因子，
  见 [SDR 支持](docs/SDR.md)。
- `sdr device-info` 与 `sdr device-record` 仅读取当前设备计数或指定的一条完整记录，
  调用者声明同一设备、同一批次后，可用 [`sdr reassemble-device-chain --same-device-and-batch` 或 SDK](docs/SDR.md#saved-device-sdr-chain) 离线核对记录链。`sol status` 与 `sol config` 只读选定声明，不启动串口会话。
  对中心仓库已保存的读取，可[核对 MRS1 链并导出原始记录字节](docs/SDR.md#saved-central-sdr-chain)。
  两份保存的 `DeviceSdrInfo` 来自同一设备和 LUN 且计数口径相同时，可用
  `before.compare(after, same_device_and_lun=true)` 比较变更指示值，并分别查看两次计数。
  也可将两份保存的请求与回复交给 [`sdr compare-device-info`](docs/SDR.md#compare-saved-device-sdr-info)。
  对同一设备、同一批次的 `DeviceRecords` 报告和完整 MDS1 链，
  `info.compare_chain_count(captures, same_device_and_batch=true)` 返回报告计数和链条数，
  可调用结果的 `matches()` 核对两者是否相等，也可运行[包内离线 CLI 示例](docs/SDR.md#saved-device-sdr-count)。
  见[只读复现索引](docs/READ_ONLY_VERIFICATION.md)。

仅 Chassis Power Control（`00/02`）与 Identify（`00/04`）作为有状态命令实现，不包含其他硬件控制写操作、
通用网络命令入口、通用 OEM 命令族、SOL 激活或数据流、FRU 写入或 SEL 修改、桥接、IPMI 1.5、
密码套件协商、Kg 覆盖或自动重连。会话管理与 SDR 预留不修改硬件配置。
OEM 传感器换算不支持。用户名/密码长度分别为 1..16 / 1..20 字节。

## 构建与测试

当前源码以 `moonc` 1.0.0-rc1 或更高版本为目标。CI 固定 `1.0.0-rc1+3c0520448`，可按[固定版本安装说明](docs/QUICKSTART.md)配置工具链。
还需 C 编译器、**OpenSSL 3 开发文件**、`pkg-config` 和 Python 3。

```sh
# macOS
brew install openssl@3 pkg-config
# Debian/Ubuntu（尚未安装时）
sudo apt-get install libssl-dev pkg-config python3 build-essential

moon update
moon check --target native --deny-warn
moon build --target native --deny-warn --frozen
```

按[离线审阅步骤](docs/QUICKSTART.md#offline-review)可复现本分支的检查，包括进程内库存读取和仓外应用导入源码包。

### 原生依赖配置

`build.py` 使用 MoonBit 官方文档中的**实验性原生 prebuild 配置**，通过 `pkg-config` 查找 OpenSSL，
并向消费方传递 `libcrypto` 链接设置。它仅查询已安装依赖，不下载、不安装，也不记录环境变量。
在 Homebrew macOS 上可自动定位 `openssl@3`。消费方需要安装相同依赖，**无需**在清单写入本机路径或配置
自定义编译器包装器。CI 固定工具链以适配此实验性接口。SDK 和 C 存根使用 native 目标。
[在独立模块运行离线示例](docs/QUICKSTART.md)。

若出现 `Legacy stdin JSON for prebuild script` 提示，无需调整构建配置。
[Moon 读取 prebuild 声明时就会发出此提示](https://github.com/moonbitlang/moon/blob/454d7df/docs/dev/reference/modules-packages.md#L159-L163)。
`build.py` 不读取标准输入。请保留该脚本，以便下游应用链接 OpenSSL 3。

## 使用

用 `moon build cmd/moonipmi --target native` 构建[含显式机箱电源控制的管理 CLI](docs/CLI.md)，
支持 `lan print`/`printconf`、`lan stats get [channel]` 和
`lan alert print [channel [destination]]`。`lan6 print <channel> support` 显示指定通道的 IPv4/IPv6 支持能力，
`lan6 print <channel> enables` 显示配置的地址启用模式。
`traffic_class`、`static_hops` 和 `flow_label` 显示 IPv6 头部设置。
`lan6 print <channel> status` 显示 IPv6 地址容量上限及 DHCPv6/SLAAC 支持情况。
`lan6 print <channel> static_addr <index>` 和 `lan6 print <channel> dynamic_addr <index>`
分别显示一条静态或动态 IPv6 地址记录。
[在合成通道上演示读取地址配置和 IPv6 头部设置](docs/DEMO.md#lan6)。

另支持
`mc getenables`、`mc watchdog get`、`mc selftest`（也接受 `bmc` 别名）及 `chassis selftest`。
[`mc info` / `bmc info`](docs/MC_INFO_CLI.md)输出完整正常 Device ID 字段、选定 IANA 来源的
制造商名称及固定参考的 OEM 产品名。`mc`/`bmc` 的 `guid` 和 `getsysinfo` 提供参考身份文本、
分块及完成码行为，未知完成码用大写十六进制显示。831 条产品记录保留 BSD [版权与许可](licenses/ipmitool-BSD.txt)，完整默认 IANA 表仍未附带。
自检命令读取已有结果，保留各自参考文本/退出码；含 LAN 自动通道选择、参考状态文本及环境凭据（`-E`）。
`chassis status`、`chassis power status` 和 `power status` 通过一次既有读取输出完整正常状态文本；
显式 `chassis power` 与 `power` 支持 on/off/cycle/reset/diag/soft，并保留参考输出和关闭行为。
`chassis poh` 提供参考通电计数文本和单精度舍入。
`chassis identify` 接受以秒为单位的时长（`0` 表示关闭识别灯）或 `force`。
省略参数时默认使用 15 秒。显式传入空字符串（`""`）时，CLI 会在连接前报参数错误。
`sdr info` 输出仓库元数据；`sdr list [all]` 与 `sensor list` 为本地
Full/Compact 传感器提供参考 CSV 格式及可读阈值设置值。`sdr list full` 与 `sdr list compact` 分别筛选 Full 与 Compact Sensor 记录，
支持文本和 `-c` CSV。`sdr elist [full|compact]` 显示编号、实体、状态和模拟读数或已触发事件。
省略选择器时按仓库顺序列出两类传感器。`sdr list event` 和 `sdr elist event` 以文本或 CSV
显示 Event-Only 记录的元数据，无需读取传感器。用 `sdr elist all` 按仓库顺序导出整机清单，
其中包含通用设备、FRU 和管理控制器定位记录。用 `-c sdr elist all > inventory.csv` 保存参考格式的 CSV。
只有 Full 和 Compact 传感器需要读数。`sdr dump <新文件>` 仅读取中央仓库原始记录，
保存后可用 `sdr readraw` 离线查看。`sdr elist generic`、`sdr elist fru` 和 `sdr elist mcloc`
仅读取 SDR 仓库元数据，分别列出一种定位记录。`sdr type Fan` 按仓库顺序汇总三类风扇记录，
`-c sdr type Fan` 输出 CSV，只轮询匹配的 Full 和 Compact 传感器。清单会将
[本地共享 Compact 记录](docs/SDR.md#shared-compact-members)按成员分别命名和读取。
`sdr get`、`sensor get` 和 `sensor reading` 在 10 秒内最多查询 1024 条 SDR 记录。
普通存储名称区分大小写，按仓库顺序取首个完整匹配项。清单命令仍以 64 条记录为限。
遍历中央 SDR、Device SDR 或 SEL 列表时，若下一条记录的 ID 为零，客户端会报错并停止，避免重新请求首条记录。
`sensor reading <id>...`
按名称输出参考文本或 CSV 模拟读数。`sensor get <name>` 读取一个支持的本地非共享 Full 模拟阈值或
Compact 离散传感器，适用时区分阈值来源。不支持阈值写入。
`fru print` 汇总设备声明支持的内建 FRU 和 SDR 中的本地逻辑 FRU，
可查看产品序列号和资产标签。定位名称支持可打印的 ASCII 和 Latin-1。`fru print/list <id>` 显示 BCD Plus、可打印和压缩 6 位 ASCII 清单字段，并以十六进制显示二进制字段。
无参数 `fru print` 的资产清单，以及 `fru decode` 和 `fru reassemble` 的保存清单，都会在二进制产品序列号和资产标签的字段名后标出 `(raw hex)`。
`fru read <编号> <新文件>` 保存一份完整的本地 FRU 镜像，可用 `fru decode` 或
`fru compare-identity` 离线核对。
`sel info` 与 `sel list`
提供分配信息及受限阈值/离散/OEM 输出。用 `sel readraw <file>` 查看保存的日志时，第 4 版事件会在已定义的标准传感器类型码旁显示名称，例如 `0x25` 对应 `Entity Presence`。冗余降级事件区分此前为完全冗余（偏移 `0x06`）或无冗余（`0x07`）。`sel time get` 读取 BMC 的 SEL 时钟。
`sel writeraw <新文件>` 按仓库顺序保存原始 SEL 记录，可用 `sel readraw` 离线复盘。
`sel elist` 不为保留传感器号 `0xff` 查询 SDR 名称。列表在时间戳恰为 `0x20000000` 时
使用 GMT 显示，在非 UTC 时区也与 ipmitool 1.8.19 一致。
复核 ipmitool 1.8.19 的档案时，参见[导入 SEL 的 OEM 厂商字段](docs/DIAGNOSTICS.md#ipmitool-sel-migration)。
跨设备发现、完整编码/事件表和 FRU/SEL 设备写入仍不支持。
`user summary`、`user list` 与 `channel getaccess` 为可打印 ASCII 名字提供参考用户/权限输出、
两种枚举及一致的读取序列；控制字符/非 ASCII 名字和账户修改仍不支持。
`channel info` 与 `channel getciphers <ipmi|sol>` 新增参考通道/权限和套件文本/CSV，
对齐参考前 12 条显示上限，SDK 保留全部记录。`session info active/all/id/handle`
为有效会话布局提供参考文本/CSV 和 handle 低 8 位截断。`channel authcap` 新增参考能力输出和
完成码触发的一次回退，SDK 默认仍为单次查询，认证角色不变。
[`dcmi discover` 与 `dcmi get_temp_reading`](docs/DCMI.md)新增能力文本、带符号温度和完成码跳过实体，
分页请求与参考一致。
`dcmi asset_tag` 读取整台平台的资产标签，SDK 保留原始标签字节。
`dcmi get_mc_id_string` 读取控制器报告的 DHCP 发现名称。
`dcmi power reading` 以模式 01 读取可选的整机输入功率统计。
`chassis policy list` 及其[类型化查询 API](docs/POWER_RESTORE_POLICIES.md)通过固定 NO_CHANGE
请求列出支持的电源恢复策略。
`chassis restart_cause` [输出已存重启原因](docs/RESTART_CAUSE_CLI.md)，包含保留值文本，不发起重启。
库还提供[启动参数读取与完整 Boot Flags 解码](docs/BOOT_OPTIONS.md)，[参数 5 CLI](docs/BOOT_FLAGS_CLI.md)
入口为 `chassis bootparam get 5 [set-selector]`；[启动状态参数 0–4](docs/BOOT_STATE_CLI.md)也可通过相同只读命令读取。
[参数 6 启动发起者信息](docs/BOOT_INITIATOR_CLI.md)新增通道/会话号/时间输出。
[邮箱块 SDK](docs/BOOT_MAILBOX.md)以二进制读取参数 7，含零号块 IANA 数值；
[显式邮箱十六进制 CLI](docs/BOOT_MAILBOX_CLI.md)接入 `bootparam get 7` 和 `bootmbox get block n`，
[IANA 名称](docs/IANA_NAMES.md)先查用户路径再查构建配置的系统路径，`IPMI_IANA_FILE` 可显式覆盖。
完整表供应、失败行为、文本/枚举仍待完成。
其他命令/选项与完整 CLI 对齐仍未完成。
数值选项接受参考的十进制/八进制/十六进制形式，拒绝下划线及重复进制前缀。

将 `pangbit/moonipmi` 以 `ipmi` 别名导入。在 async 函数中，由应用提供明确授权的对端地址与凭据：

```moonbit
let client = @ipmi.Client::connect(addr, username, password, timeout_ms=2000)
defer client.abort()
let device = client.read(GetDeviceId).device_id()
client.close()
```

当前检出版本的只读元数据：

`DeviceId` 补充 `provides_device_sdrs` 与 `additional_device_support` 位图；后者 bit7..0
依次表示机箱、桥、IPMB 事件生成/接收、FRU、SEL、SDR 仓库、传感器能力。
Device SDR 与 SDR 仓库是不同能力，这些只是设备自报信息，不证明其他命令已可用。
机箱提供入侵、前面板锁定、驱动器与风扇故障便捷入口，历史事件和可选面板信息仍保留原始值。
传感器优先使用 `reading.usable_raw_reading()`：不可用或停扫时返回 `None`，不把无效值替换为零；
仅关闭事件消息不影响读数。发现传感器和工程值时，使用 `client.sdr_records()`、`record.sensor()`、
`client.read_sensor(sensor)`，再调用 `sensor.value(reading)`、`state(reading)` 与 `unit()`。
枚举区分缺失、不支持与数值零，读取前可检查 `sensor.read_support()`。
[SDR 示例与边界](docs/SDR.md) 实际运行 ipmitool `sdr`/`sensor` 对同一合成仓库进行对照。

用 `sdr decode-reading` 可复放已保存的 Full 或 Compact 传感器读数，支持 ASCII、六位压缩 ASCII 和 BCD Plus 标识。
保存的阈值、校准和事件配置使用相同的压缩长度规则。`fru inspect-slot` 也接受非共享在位记录的压缩标识。[保存的传感器读数](docs/SDR.md)。

离线命令 `host decode-ssif-sdr` 从已保存的单段或多段回复解码一条完整 SDR，命令失败时报告完成码。[保存的 SSIF 读取](docs/HOST_INTERFACE.md)。

失败完成码保留在 `Response.completion_code`，类型化成功结果解析器会拒绝失败响应。
网络、报文、认证或重放错误会关闭客户端，避免不确定状态下重发。
`abort()` 可重复调用且不发送报文；BMC 端会话可能保留到其超时。
使用 `moon add pangbit/moonipmi@0.2.0` 安装已发布的 SDK。
参见 [SDK 迁移说明](CHANGELOG.md#sdk-020-migration)和[本地 ZIP 快速入门](docs/QUICKSTART.md#local-package)。
0.1.0 请使用普通 IPv4 地址：映射式 IPv6 表示可能绕过非单一对端地址限制。
如需复现原始实验性版本，使用 `moon add pangbit/moonipmi@0.1.0`。
可在 Git 源码检出中运行[只读 CLI 回环演示](docs/DEMO.md)。

## 设计、证据与对照

参见[三个使用场景](docs/SCENARIOS.md)、[可复现演示](docs/DEMO.md)、[客户端对照](docs/COMPARISON.md)、
[只读功能复现索引](docs/READ_ONLY_VERIFICATION.md)、[范围/证据](docs/STATUS.md)、[安全说明](SECURITY.md)、
[贡献指南](CONTRIBUTING.md)。
`moon info` / `moon doc` 可生成 API 描述与文档。

协议依据是 **IPMI v2.0 规范**，重点包括第 13 节 RMCP+、20.1 Get Device ID、
28.2 Get Chassis Status、33 SDR Repository、35.14 Get Sensor Reading、43 Sensor Data Records。已实现的只读、SDR 和诊断功能使用单独构建的
[ipmitool 1.8.19](https://github.com/ipmitool/ipmitool/tree/19d78782d795d0cf4ceefe655f616210c9143e62)（BSD-3-Clause）做测试对照。
Mooncakes 包不含 ipmitool 二进制。包内的 OEM 产品名称表改编自该项目，随附[版权声明和许可全文](licenses/ipmitool-BSD.txt)。
辅助对照项目是
[bougou/go-ipmi](https://github.com/bougou/go-ipmi)，Apache-2.0，查阅版本
[`d4fb9c6`](https://github.com/bougou/go-ipmi/tree/d4fb9c6923cb22f7e3c982590e57f1f2c3b58ce6)。
它是参考，不是运行时依赖或背书。固定版本参考 BMC 将响应请求者地址硬编码为 `0x20`，
未回显请求中的 `0x81`。moonipmi 现默认与 ipmitool 一样容忍该字段，不需兼容开关。
两者均成功读取设备标识和机箱状态，读取传感器时均收到参考 BMC 的完成码 `0xc1`。
**尚未与该 go-ipmi BMC 完整三读互通**。另已通过三客户端对共同 Python 模拟器的
三项读取、代表性状态边界与两类错误对照。本次仅调整请求者地址，不照搬 ipmitool 对其他畸形字段的宽容行为。
详见[策略、风险与对照](docs/COMPARISON.md)、[证据与限制](docs/STATUS.md)和 [NOTICE](NOTICE)。
这些实现仅用于验证，不是运行时依赖。请求者地址兼容改动已随 0.2.0 发布，Mooncakes 0.1.0 仍保留原校验。

Apache-2.0。个人维护；首次稳定发布前 API 可能变化。
