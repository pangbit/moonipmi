# Reproduce the read-only demo / 复现只读演示

This demonstration uses only `127.0.0.1` and synthetic data. It does not need
BMC access, a privileged port, a password supplied by the operator, or any
hardware-control command. Install the dependencies listed in the README first.

演示仅使用 `127.0.0.1` 和合成数据，不需要真实 BMC、特权端口、操作者提供的密码，
也不执行硬件控制命令。先安装 README 中列出的依赖。

For goal-oriented workflows and expected data, see [three use scenarios](SCENARIOS.md).
面向实际用途的流程和预期数据见[三个使用场景](SCENARIOS.md)。

## Read-only CLI walkthrough / 只读 CLI 演示

From a Git source checkout, build the native CLI and run the demo check. It
starts a fresh synthetic BMC on a temporary IPv4 loopback port for each command.
It supplies its own synthetic credentials and IANA entry. Install Python 3 and
OpenSSL along with the native build dependencies described in the README.

在 Git 源码检出中构建原生 CLI 并运行演示检查。每条命令使用临时 IPv4 回环端口上的独立
合成 BMC。脚本自带合成凭据和 IANA 条目。请安装 Python 3、OpenSSL 及 README 中的原生构建依赖。

```sh
moon build cmd/moonipmi --target native --deny-warn
python3 tools/read_only_demo_check.py \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe
```

Expected summary / 预期摘要

```text
mc info -> Device ID 18, IPMI Version 2.0, Manufacturer ID 343, Product ID 4660
chassis power status -> Chassis Power is on
sdr list all -> Temp, 42 degrees C, ok
sensor reading Temp -> Temp, 42
PASS: 4 read-only cases, 4 loopback sessions
```

The fixture uses suite 17 and User privilege. It answers Get Device ID, Get
Chassis Status and the SDR repository and sensor reads. The SDR reservation
supports reading record fragments. The named sensor reading uses the Celsius
unit shown in the SDR result. The check verifies the requested reads and
session close for every command.

模拟器使用套件 17 和 User 权限，应答设备标识、机箱状态、SDR 仓库及传感器读取。
SDR 预留用于分段读取记录。按名称读取的温度单位以 SDR 列表为准。检查逐条核对请求与会话关闭。

### Optional ipmitool comparison / 可选 ipmitool 对照

With the fixed ipmitool 1.8.19 build, run the same four cases on both clients.
The comparison checks the selected identity fields, power status, SDR result
and temperature. The report records the source, binary and reference identities
and the loopback request traces. [Build the fixed reference](IPMITOOL_REFERENCE.md).

使用固定的 ipmitool 1.8.19 构建时，可以让两个客户端执行同样四个用例。对照覆盖选定的身份字段、
电源状态、SDR 结果与温度。报告记录源码、二进制、参考身份及回环请求轨迹。[构建固定参考](IPMITOOL_REFERENCE.md)。

```sh
python3 tools/read_only_demo_check.py \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --reference-profile _build/ipmitool-reference/profile.json \
  --output _build/read-only-demo.json
```

This runs eight synthetic sessions. Passing an explicit `--ipmitool` binary
instead checks the version and labels the result `UNFROZEN_VERSION_ONLY`.
The go-ipmi server check below retains its separate Get Sensor Reading limitation.

此模式执行八个合成会话。显式传入 `--ipmitool` 二进制时仅核对版本，并标记为
`UNFROZEN_VERSION_ONLY`。下文的 go-ipmi 服务端检查仍有独立的 Get Sensor Reading 限制。

## LAN6

Synthetic channel 14 supports IPv6-only and dual-stack addressing. Its configured
mode is IPv4. Run both read commands together with the native CLI built above.

合成通道 14 支持仅 IPv6 和双栈，当前配置为仅 IPv4。构建上文的原生 CLI 后，一次运行两条查询。

```sh
python3 tools/read_only_demo_check.py --lan6 \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe
```

```text
lan6 print 14 support -> IPv6/IPv4 Support:
    IPv6 only: yes
    IPv4 and IPv6: yes
    IPv6 Destination Addresses for LAN alerting: no
lan6 print 14 enables -> IPv6/IPv4 Addressing Enables: ipv4
PASS: LAN6 addressing demo, 2 loopback sessions
```

Each command opens a separate loopback session with the same fixture configuration.
The demo checks the exact parameter 50 and 51 requests and verifies both sessions
close. Add `--reference-profile _build/ipmitool-reference/profile.json` for the
optional fixed ipmitool comparison.

两条命令各自打开一个回环会话，使用同一份合成配置。演示核对参数 50 和 51 的请求及两次会话关闭。
加上 `--reference-profile _build/ipmitool-reference/profile.json` 可选用固定 ipmitool 对照。

### IPv6 header configuration / IPv6 头部配置

Run the optional header scenario to read the synthetic BMC's configured IPv6
traffic class, static hop limit and flow label together.

运行可选的 header 场景，一次查看合成 BMC 配置的 IPv6 流量类别、静态跳数限制和流标签。

```sh
python3 tools/read_only_demo_check.py --lan6 headers \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe
```

```text
lan6 print 14 traffic_class -> IPv6 Header Traffic Class: 184
lan6 print 14 static_hops -> IPv6 Header Static Hop Limit: 255
lan6 print 14 flow_label -> IPv6 Header Flow Label: 703710
PASS: LAN6 header configuration demo, 3 loopback sessions
```

The demo checks the exact reads of parameters 52, 53 and 54 and verifies that
each session closes. The same optional reference profile compares all three
configuration reads with the fixed ipmitool build.

演示核对参数 52、53 和 54 的请求及每次会话关闭。可选用同一个参考 profile，
让固定 ipmitool 构建对照这三项配置读数。

## Protocol loopback example / 协议回环示例

From the repository root / 在仓库根目录运行：

```sh
moon update
moon build examples/loopback --target native --deny-warn
python3 tools/interop.py _build/native/debug/build/examples/loopback/loopback.exe
```

The Python simulator binds a temporary loopback UDP port and launches the MoonBit
example. Expected results / Python 模拟器监听临时本地 UDP 端口并启动 MoonBit 示例，预期结果：

```text
PASS: authenticated suite 17, three read-only commands, graceful close
PASS: independent Python emulator verified RAKP, packet integrity and all five commands
```

The five commands are Set Session Privilege, Get Device ID, Get Chassis Status,
Get Sensor Reading and Close Session. Only the middle three read hardware-style
values; the first and last manage the simulated session. All processes and
sockets are closed after the demonstration, including on a failed check.

五条命令分别是设置会话权限、读取设备标识、读取机箱状态、读取传感器原始值、关闭会话。
中间三条是只读数据访问，首尾只管理模拟会话。成功或失败后都会关闭进程和 socket。

## Independent fixture cross-check / 独立交叉检查模拟器

With ipmitool installed (`brew install ipmitool` or the distribution package), run:

```sh
ipmitool -V
python3 tools/ipmitool_check.py
```

This launches the third-party ipmitool client against our Python fixture, using
only loopback and fixed synthetic credentials. It verifies suite 17, the synthetic
Device ID and graceful close. Expected output:

```text
PASS: ipmitool verified the Python fixture (suite 17, Device ID, graceful close)
```

This is an independent check of the fixture's protocol/crypto behaviour, **not**
a claim that moonipmi connected to a real BMC or that all ipmitool commands work.
The fixture answers only the required capability discovery and read-only exchange;
it rejects unsupported automatic discovery commands and implements no hardware writes.
ipmitool is optional validation tooling, not a runtime dependency.

安装 ipmitool 后运行上述命令。第三方客户端只连接本机 Python 模拟器，使用固定合成凭据，
验证套件 17、合成设备标识和关闭。此检查交叉验证模拟器的协议/密码学行为，**不代表**
moonipmi 已连接真实 BMC 或支持 ipmitool 所有命令。模拟器仅应答必要能力查询与只读交互，
拒绝不支持的自动发现命令，不实现硬件写操作。ipmitool 仅为可选验证工具，不是运行时依赖。

## Pinned go-ipmi reference / 固定版本 go-ipmi 对照

This optional check additionally requires Go 1.24 or later and network access
for Go module downloads. Go is **not** a library runtime dependency. It runs the
unmodified reference server with an entirely in-memory mock HAL, suite 17 only,
IPMI 1.5 disabled and the same fixed synthetic user. The adapter cannot bind a
non-loopback address or select a hardware HAL.

可选检查需要 Go 1.24 或以上版本，以及下载 Go 模块的网络。Go **不是**库的运行时依赖。
它使用未修改的 go-ipmi 参考服务端，后端全部是内存模拟 HAL，只启用套件 17、禁用 IPMI 1.5，
使用固定的合成用户。适配器不能监听非 loopback 地址，也不能选择真实硬件 HAL。

```sh
go -C tools/go-reference build -mod=readonly -o ../../_build/reference-bmc .
python3 tools/go_interop.py \
  _build/native/debug/build/examples/comparison/comparison.exe \
  _build/reference-bmc --compare-reads
```

The reference is pinned in `tools/go-reference/go.mod` and `go.sum` to commit
`d4fb9c6923cb22f7e3c982590e57f1f2c3b58ce6`. Its non-echoed requester address is
now accepted like ipmitool. Both clients return matching Device ID and Chassis
Status. Both receive completion `0xc1` for Get Sensor Reading, unsupported by this
reference server. The runner checks that exact code, not arbitrary failures.
The old `--expect-address-rejection` mode has been removed. The original loopback
example still requires all three reads and therefore does not pass on this server.

参考版本由 go.mod 与 go.sum 固定到上述提交。其未回显的请求者地址现与 ipmitool 一样被接受。
两客户端均返回一致的设备标识和机箱状态；读取传感器均收到 `0xc1`，该参考服务端未实现此命令。
运行器核对具体完成码，不将任意失败算作通过。旧 `--expect-address-rejection` 模式已移除；
原 loopback 示例仍要求三读，因此在此服务端不能通过。

## What this proves / 证明范围

The protocol loopback example covers RAKP authentication, encrypted/integrity-protected
request/response framing, three read-only results, and graceful close between
independent implementations. The go-ipmi check demonstrates two successful reads
and the unsupported sensor command, not full three-read interoperability.
Unit tests cover rejection and timeout cases.
Neither demonstration proves real-BMC compatibility, full IPMI coverage, a
security audit, or compliance with a competition's submission rules.

协议回环示例验证独立实现之间的 RAKP 认证、加密/完整性保护报文、三项只读结果与正常关闭。
go-ipmi 对照证明两项成功读取和未支持的传感器命令，不是完整三读互通。拒绝畸形输入和超时由单元测试覆盖。演示不代表真实 BMC 兼容、完整 IPMI、安全审计，
也不代表已满足赛事申报规则。

## Same-target client comparison / 同目标客户端对照

See [COMPARISON.md](COMPARISON.md) for the bounded three-client matrix and the
separate reproduction of ipmitool's permissive response-address handling.
This extends validation tooling, not the library's supported command set.

三客户端的小范围同目标矩阵，以及独立的 ipmitool 地址宽容行为复现，见上述对照文档。
这是验证工具扩展，不扩大库的命令范围。
