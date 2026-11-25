# Saved host interface capabilities / 已保存的主机接口能力

`moonipmi host decode-capabilities <ssif|kcs|smic|bt> <file>` decodes one
existing local binary file. Supply only the bytes after a successful
completion code, not a full message, a device path or the completion code.
The layouts come from IPMI v2.0 rev. 1.1, Tables 22-12 and 22-13.

- SSIF: four bytes, including the leading reserved byte. The result names
  known transaction modes, separates the PEC declaration and shows both
  advertised message-size limits. Unknown flags and version codes stay raw.
- KCS and SMIC: three bytes, including the leading reserved byte. A reported
  `0xFF` input limit means at least 255 bytes, not exactly 255. The parser
  does not invent an output limit.
- BT: five bytes. Sizes are limits for the length fields, excluding the
  length bytes themselves. Response time and recommended retries are
  reported metadata; the CLI does not wait or retry an interface operation.

The command accepts no BMC options. It does not open a host driver, IO port,
SMBus device or network connection, and cannot test hardware support. Wrong
lengths or invalid zero fields fail before output. SDK:
`decode_host_interface_capabilities(kind, bytes)` or, for a response already
obtained by the caller, `Response::host_interface_capabilities(kind)`.

`moonipmi host decode-capabilities <ssif|kcs|smic|bt> <file>` 仅解码已存在的二进制文件，
内容是成功完成码之后的载荷，不是完整报文或设备路径。SSIF 分别显示模式、PEC 和输入输出大小；
KCS/SMIC 的 `0xFF` 表示至少 255 字节，不补造输出上限。BT 的长度字段和超时/重试值仅供查看。
不打开主机接口或网络、不改变设备、不宣称驱动可用。

Synthetic native CLI check / 合成原生命令检查：

```sh
moon build cmd/moonipmi --target native --frozen
python3 tools/host_capabilities_file_check.py _build/native/debug/build/cmd/moonipmi/moonipmi.exe
```
