# Native quickstart / 原生快速入门

Use the native MoonBit toolchain, a C compiler, Python 3, `pkg-config` and
OpenSSL 3 development headers and libraries. These steps use
`moonc v0.10.20+65efd5b93`. On macOS with Homebrew, install `openssl@3` and
`pkg-config`. On Debian or Ubuntu, install `libssl-dev`, `pkg-config`,
`python3` and `build-essential`.

请安装 MoonBit native 工具链、C 编译器、Python 3、`pkg-config` 和 OpenSSL 3 开发头文件及库。
以下步骤使用 `moonc v0.10.20+65efd5b93`。macOS 可用 Homebrew 安装 `openssl@3` 和
`pkg-config`。Debian 或 Ubuntu 可安装 `libssl-dev`、`pkg-config`、`python3` 和 `build-essential`。

## Run the published SDK offline / 离线运行已发布的 SDK

Create an independent module and install the published `0.1.0` SDK. With an
empty cache, `moon add` downloads dependencies from Mooncakes.

创建独立模块并安装已发布的 `0.1.0` SDK。缓存为空时，`moon add` 会从 Mooncakes 下载依赖。

```sh
moon new moonipmi-offline --user demo
cd moonipmi-offline
moon add pangbit/moonipmi@0.1.0
```

Replace `cmd/main/moon.pkg` with the following package definition.
替换 `cmd/main/moon.pkg`。

```text
import {
  "pangbit/moonipmi" @ipmi,
}

pkgtype(kind: "executable")

options(
  supported_targets: "native",
)
```

Replace `cmd/main/main.mbt` with the offline sample.
用离线示例替换 `cmd/main/main.mbt`。

```moonbit
///|
fn main raise {
  let request = @ipmi.ReadCommand::GetDeviceId.encode(0)
  println("Offline Get Device ID request (no network I/O):")
  println(request)
  let open = @ipmi.open_session_request(7, 0x11223344U)
  let packet = @ipmi.encode_handshake(0x10, open)
  let decoded = @ipmi.decode_handshake(packet)
  println("RMCP+ Open Session payload bytes: \{decoded.payload.length()}")
  println("Cipher suite 17, User privilege. No session has been authenticated.")
}
```

Build and run with the installed dependencies.
使用已安装的依赖构建并运行。

```sh
moon build cmd/main --target native --deny-warn --frozen
moon run cmd/main --target native --deny-warn --frozen
```

Expect a Get Device ID request and an Open Session payload length of 32 bytes.
The sample only encodes and decodes bytes locally. The package's `build.py`
discovers OpenSSL 3 and supplies the native link settings.

预期打印 Get Device ID 请求和 32 字节的 Open Session 载荷长度。示例只在本地编码和解码字节。
包内的 `build.py` 查找 OpenSSL 3 并提供原生链接设置。

## Try the current CLI / 体验当前 CLI

From the Git source checkout, run the read-only CLI walkthrough for Device ID,
chassis power status, SDR listing and temperature. It uses a synthetic loopback
BMC. The optional comparison uses the fixed ipmitool 1.8.19 reference.
The LAN6 demo shows supported addressing modes and the configured mode on the
same synthetic channel. [CLI walkthrough](DEMO.md) · [LAN6 demo](DEMO.md#lan6).

从 Git 源码检出运行只读 CLI 演示，查看设备标识、机箱电源状态、SDR 列表和温度。
演示使用本机回环上的合成 BMC，可选固定 ipmitool 1.8.19 对照。
LAN6 演示在同一个合成通道上展示支持的地址能力和配置的启用模式。[CLI 演示与参考命令](DEMO.md) · [LAN6 演示](DEMO.md#lan6)。
