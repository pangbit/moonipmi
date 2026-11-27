# Native quickstart / 原生快速入门

For the current checkout, install the MoonBit native compiler pinned in CI on
Apple Silicon macOS or x86-64 Linux. CI checks the first word of `moonc -v`
against `v1.0.0-rc1+3c0520448`.

当前源码使用以下命令安装 CI 固定的编译器，适用于 Apple Silicon macOS 或 x86-64 Linux。
`moonc -v` 的首个字段应为 `v1.0.0-rc1+3c0520448`。

```sh
curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash -s -- '1.0.0-rc1+3c0520448'
export PATH="$HOME/.moon/bin:$PATH"
moonc -v
```

You also need a C compiler, Python 3, `pkg-config` and OpenSSL 3 development
headers and libraries. On macOS with Homebrew, install `openssl@3` and
`pkg-config`. On Debian or Ubuntu, install `libssl-dev`, `pkg-config`,
`python3` and `build-essential`.

还需 C 编译器、Python 3、`pkg-config` 和 OpenSSL 3 开发头文件及库。
macOS 可用 Homebrew 安装 `openssl@3` 和
`pkg-config`。Debian 或 Ubuntu 可安装 `libssl-dev`、`pkg-config`、`python3` 和 `build-essential`。

If the native build reports that it cannot find OpenSSL 3, first check
`pkg-config --modversion libcrypto`. On Homebrew macOS the build also tries
the `openssl@3` formula prefix. It never installs a missing dependency.

若原生构建提示找不到 OpenSSL 3，先核对 `pkg-config --modversion libcrypto`。
在 macOS 上还会尝试 Homebrew 的 `openssl@3` 安装位置，但不会自动安装依赖。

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

<a id="local-package"></a>

## Run from a local source ZIP / 从本地源码 ZIP 运行

The published 0.1.0 archive and the local 0.2.0 candidate both contain the SDK and its offline example.
If you are updating an existing application instead of starting the example,
check the [SDK migration notes](../CHANGELOG.md#sdk-020-migration) for exhaustive
`ReadCommand` matches and complete `DeviceId` patterns.
From the directory containing your ZIP, set `archive` to its filename and unpack
it into a new directory. Moon fetches `moonbitlang/async` if it is missing from
the cache.

已发布的 0.1.0 包和从当前源码打出的本地 0.2.0 候选包都包含 SDK 和离线示例。
已有应用升级时，请看 [SDK 迁移说明](../CHANGELOG.md#sdk-020-migration)，核对
`ReadCommand` 穷尽匹配和 `DeviceId` 完整解构。
在 ZIP 所在目录将 `archive` 设为实际文件名，再解包到新目录。缓存中缺少 `moonbitlang/async` 时，Moon 会下载它。

```sh
archive=pangbit-moonipmi-0.2.0.zip
python3 -m zipfile -e "$archive" moonipmi-local
cd moonipmi-local
moon run examples/offline --target native --deny-warn
```

The example prints a 32-byte Open Session payload. To try CLI help, check the
unpacked directory for `cmd/moonipmi/moon.pkg`. The checkout ZIP includes this
entry point. With the Mooncakes 0.1.0 ZIP, continue directly to the application
import steps below. Both paths run offline once dependencies are installed.

示例会打印 32 字节的 Open Session 载荷长度。要查看 CLI 帮助，请检查解包目录中是否有
`cmd/moonipmi/moon.pkg`。当前源码包包含这个入口。使用 Mooncakes 0.1.0 下载包时，直接继续下方的
仓外应用导入步骤。依赖就绪后，两条路径均可离线运行。

```sh
moon run cmd/moonipmi --target native --deny-warn -- -h
```

The CLI help lists reads such as `mc info`, `chassis power status` and `sdr list`. For scripts, use
`-c sdr list` for CSV on both moonipmi and ipmitool 1.8.19. Bare `sdr list`
already prints CSV in moonipmi and prints text in ipmitool. [SDR output and status details](SDR.md#sdr-listing-acceptance--sdr-清单验收).

CLI 帮助列出 `mc info`、`chassis power status`、
`sdr list` 等只读命令。脚本在 moonipmi 和 ipmitool 1.8.19 上都可用 `-c sdr list` 指定 CSV。
裸 `sdr list` 在 moonipmi 默认输出 CSV，在 ipmitool 默认输出文本。[SDR 输出与状态说明](SDR.md#sdr-listing-acceptance--sdr-清单验收)。

To import this ZIP into a new application, return to the parent of `moonipmi-local`
and create a workspace containing both modules.

要在新应用中导入这个 ZIP，请回到 `moonipmi-local` 的上一级目录，创建包含两个模块的工作区。

```sh
moon new moonipmi-offline --user demo
moon work init moonipmi-offline moonipmi-local
```

For the local candidate, add `import { "pangbit/moonipmi@0.2.0" }` to the new application's `moon.mod`
(use `@0.1.0` for the registry archive)
and use the two `cmd/main` files shown above. The workspace resolves
`pangbit/moonipmi` to the unpacked directory. From `moonipmi-offline`,
run `moon run cmd/main --target native --deny-warn`.

使用本地候选包时，在新应用的 `moon.mod` 中加入 `import { "pangbit/moonipmi@0.2.0" }`
（使用已发布的包时填写 `@0.1.0`），并使用上面的两个
`cmd/main` 文件。工作区会从解包目录解析 SDK。在 `moonipmi-offline` 中执行
`moon run cmd/main --target native --deny-warn` 即可运行。

<a id="offline-review"></a>

## Reproduce the offline review / 复现离线检查

From the source checkout, use the native toolchain and dependencies listed above.
With those dependencies already cached, this single command checks the
independently imported SDK, the normal native CLI and the exact checkout:

```sh
python3 examples/power_supply_replacement/check_offline.py \
  --expect-commit "$(git rev-parse HEAD)" --json-receipt
```

依赖已缓存时，可用上面一条命令验证当前精确提交、独立导入的 SDK 和正常原生 CLI。
机器可读凭证输出到 stdout；构建与检查进度在 stderr。

The following steps keep the SDK ZIP and binary for separate checks.
The first check resolves the MoonBit dependencies if needed. The replay uses
recorded outputs from ipmitool 1.8.19. The last command creates a temporary
application outside the checkout, imports the unpacked ZIP and verifies the
replacement power supply's serial number and asset tag.

从源码检出目录使用上文所列原生工具和依赖。首条命令会按需解析 MoonBit 依赖。
回放使用固定版 ipmitool 1.8.19 的已记录输出。最后一条命令在仓外新建临时应用，
从 ZIP 导入 SDK，核对更换件序列号和资产标签。

```sh
moon check --target native --deny-warn
moon build --target native --deny-warn --frozen
moon test . --target native --deny-warn --frozen --filter 'FRU chassis board product retain fields and raw image'
python3 examples/power_supply_replacement/replay.py
python3 examples/power_supply_replacement/replay_capture_cli.py _build/native/debug/build/cmd/moonipmi/moonipmi.exe
moon package --frozen
python3 tools/offline_package_check.py _build/publish/pangbit-moonipmi-*.zip
python3 examples/power_supply_replacement/replay_saved_inventory.py _build/publish/pangbit-moonipmi-*.zip
```

The current offline review workflow lists macOS and Ubuntu jobs for pushes
and pull requests targeting `main` or `review/offline-public-candidate`.
Earlier CI receipts describe only the workflow and source at their own commits.
The package check imports the unpacked module into a new application, uses
the two code examples from this packaged page, and checks the replacement
FRU fields in the same run. Only the declared async dependency is copied
from the preinstalled cache. This tests a source ZIP, not an installation
from a published version or a cold registry cache.

当前工作流对 `main` 和 `review/offline-public-candidate` 的推送与目标 PR
配置了 macOS 和 Ubuntu 任务。历史回执只覆盖对应提交的源码与工作流。
包检查会在独立应用导入解包后的模块，使用打包后的本页示例，并在同一次运行核对更换件 FRU 字段。
只从本地缓存复制已声明的 async 依赖，不验证已发布版本的安装或空缓存时的包仓库访问。

## Try the current CLI / 体验当前 CLI

From the Git source checkout, run the read-only CLI walkthrough for Device ID,
chassis power status, SDR listing and temperature. It uses a synthetic loopback
BMC. The optional comparison uses the fixed ipmitool 1.8.19 reference.
The LAN6 demo shows supported addressing modes and the configured mode on the
same synthetic channel. [CLI walkthrough](DEMO.md) · [LAN6 demo](DEMO.md#lan6).

从 Git 源码检出运行只读 CLI 演示，查看设备标识、机箱电源状态、SDR 列表和温度。
演示使用本机回环上的合成 BMC，可选固定 ipmitool 1.8.19 对照。
LAN6 演示在同一个合成通道上展示支持的地址能力和配置的启用模式。[CLI 演示与参考命令](DEMO.md) · [LAN6 演示](DEMO.md#lan6)。
