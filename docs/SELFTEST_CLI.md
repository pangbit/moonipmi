# Stored self-test results CLI / 已有自检结果 CLI

The unreleased native CLI now exposes `mc selftest`, `bmc selftest` and
`chassis selftest`. Each sends one empty-payload Get Self Test Results (`06/04`)
using the existing `Client.self_test()` and complete two-byte decoder. It reads
stored results without initiating a test, resetting the BMC or changing settings.
Connection options follow the [restricted CLI](CLI.md); authentication, privilege,
timeouts and retry policy are unchanged.

未发布原生 CLI 新增上述三条命令，每项通过既有 API 和完整两字节解码器发送一次无参数 `06/04`。
仅读取已有结果，不发起测试、复位或改设置；连接选项沿用[受限 CLI](CLI.md)，认证、权限、时限及
重试策略保持原状。

## Reference behavior / 参考行为

Names are case-sensitive. Both reference dispatchers ignore trailing arguments,
and CSV mode retains ordinary text. Ignored words never execute another command.
All valid result reads close the session before the process returns its status,
including a nonzero MC result. Such results are status stdout with empty stderr;
they are separate from an IPMI completion error or failed acquisition.

名称区分大小写，参考的两个分发器均忽略尾随参数，CSV 模式仍输出普通文本。被忽略的词不会作为
另一命令执行。合法结果均在退出前关闭会话，含 MC 非零结果；这类结果输出状态 stdout、stderr
为空，与 IPMI 完成码错误或采集失败不同。

| Result code | MC / BMC text and exit | Chassis text and exit |
|---|---|---|
| `55` | `Selftest: passed`, 0 | `Self Test Results    : passed`, 0 |
| `56` | `Selftest: not implemented`, 1 | `not implemented` after the chassis prefix, 0 |
| `57` | `Selftest: device corrupted`; detail bits 7..0 with MC labels, 1 | `device error`; detail bits 0..7 in bracketed chassis labels, 0 |
| `58` | Fatal error plus two-digit lowercase failure byte, 1 | `Fatal hardware error: xxh`, 0 |
| `ff` | `Selftest: N/A` with no newline, 1 | `Device-specific failure ffh:xxh`, 0 |
| Other / 其他 | Two uppercase hex bytes and device-specific text, 0 | Two lowercase hex bytes and chassis-specific text, 0 |

Only `57` interprets the detail byte as corruption flags. Every standard bit and
the reference order, labels, indentation, hexadecimal case and final-newline
behavior are preserved. A chassis zero exit is the reference command result,
not a declaration that the reported device is healthy.

只有 `57` 将详情字节解释成损坏位图；各标准位及参考顺序、标签、缩进、十六进制大小写和末尾换行
均保留。机箱命令零退出遵循参考命令规则，不表示报告的设备健康。

Acquisition errors produce no status stdout, use the existing static diagnostics
and exit 1. The existing decoder rejects zero/one-byte and extra-byte layouts;
the reference has unchecked two-byte access and ignores extra bytes. Diagnostic
and local-abort/remote-close differences remain open. Post-output close failures,
other dispatch/getopt edges and real-device behavior are not fully accepted.

采集失败不输出状态，沿用静态诊断并退出 1。既有解码器拒绝零/一字节及多余字节；参考无检查地
访问两字节，忽略多余字节。诊断和本地中止/远端关闭差异继续保留；输出后关闭失败、其他分发/
getopt 边界及实机行为尚未完整验收。

## Focused validation / 针对性验证

```sh
moon test cmd/moonipmi --target native --deny-warn --frozen
python3 tools/selftest_cli_check.py \
  --reference-profile _build/ipmitool-reference/profile.json \
  --moon-client _build/native/debug/build/cmd/moonipmi/moonipmi.exe \
  --output _build/selftest-cli-comparison.json
```

The checker runs actual CLI binaries against separately reset synthetic loopback
peers with synthetic environment credentials. Its 89 executions / 49 leaves are:

- 32 full stdout/stderr/exit/read-sequence matches: 15 MC and 15 chassis cases
  cover all result categories, eight individual corruption bits, empty/all flags
  and padded hex case; two more cover the BMC alias, CSV and ignored trailing words.
- Four regressions: existing global enables, watchdog, automatic LAN statistics
  and one explicit LAN alert.
- Four retained differences: completion denial and an extra byte for both MC and
  chassis, recording the existing length/diagnostic/cleanup mismatch.
- Nine local boundaries: zero/one-byte responses for both paths and five rejected
  reset, missing-command and case variants. All five fail before connection.

检查器以真实 CLI 二进制、合成环境凭据及每次重置的回环模拟对端执行上述有限用例，记录完整
stdout/stderr/退出码及请求/响应。每次自检只允许无参数 `06/04` 及既有会话/参考初始化；回归读取
也按白名单核对，统计清零、设置与控制不被允许。短响应不借用参考未指定尾部值作为通过证据。

The checker covers stored self-test results on a synthetic peer, including
different chassis and MC result exits. Full family acceptance and hardware
validation remain open.

检查器使用合成模拟对端，覆盖存储的自检结果和机箱与 MC 的不同退出码。完整功能族及实机仍待验收。

Pinned sources: [MC self-test and dispatcher](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_mc.c),
[chassis self-test and dispatcher](https://github.com/ipmitool/ipmitool/blob/19d78782d795d0cf4ceefe655f616210c9143e62/lib/ipmi_chassis.c).
