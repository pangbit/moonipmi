# Security / 安全

Only cipher suite 17 and User privilege are supported. RAKP2/RAKP4 are verified;
packet HMAC is checked before AES-CBC decryption or padding validation. Nonces
and IVs come from OpenSSL RAND_bytes. Authentication tags are compared using
CRYPTO_memcmp. Session IDs, request identities and increasing sequence numbers
are checked. The response requester-address byte is not used for correlation,
matching ipmitool 1.8.19; a wrong echo alone is no longer an error. This removes
one diagnostic/misrouting check, not authentication. Responder address, both LUNs,
netfn, command, sequence and checksums remain checked. The connected peer, session
ID, HMAC and anti-replay checks still apply; `decode_response` alone is only a
codec and does not authenticate. Authentication, packet validation and transport
errors during an exchange close the client. A later command-specific decoding
error need not close it. Use a single client sequentially and abort it after
an uncertain result. There is no anonymous access, downgrade or transport retry.
Some reads have explicit recovery rules, including the CLI authcap fallback and
the bounded FRU busy restart.

The high-level client exposes typed read-only device/sensor/chassis diagnostics,
bounded SDR/FRU/SEL retrieval and session housekeeping, plus explicitly selected
Chassis Power Control (`00/02`) and Identify (`00/04`) actions. FRU/SEL enforce
total size/count and whole-operation deadlines; they never write inventory or logs.
No other hardware write family or generic command dispatcher is exposed.
The low-level `encode_request` function only returns bytes and sends nothing.
Use only explicitly authorised systems and isolated management networks. Even
read-only requests may leave audit records and consume BMC resources. UDP peer
filtering is not a replacement for authentication. No real BMC or credential
has been used for the tests in this repository.

Chassis Power Control and Identify are state-changing: power control can power off,
power on, cycle, reset, issue a diagnostic interrupt or request an ACPI soft shutdown;
identify can activate, time-limit, stop or force identification. Use them only
on a separately authorised target after confirming privilege and maintenance
impact. A lost response leaves the outcome uncertain and is never retried
automatically. A Close Session failure does not prove that the power action was
not executed. Current power-control evidence is synthetic loopback only, not
hardware permission or production-safety evidence.

This is experimental, not security-audited. IPMI/RAKP permits offline password
attacks by an active peer; use strong unique credentials and a trusted management
network. The MoonBit garbage-collected representation does not guarantee prompt
zeroization of every credential/key copy. Do not log credentials, session keys,
RAKP authentication material, captures, private addresses, serial numbers, GUIDs
or unredacted logs. Client/key types deliberately have no derived Show/Debug.

`build.py` is a read-only dependency-discovery script executed by the MoonBit
native build configuration. Review it like any build-time code. It uses installed
pkg-config metadata, does not download or install code, and does not print the
environment. Dependencies and build tools still form part of the trusted chain.

Report vulnerabilities through GitHub private vulnerability reporting if enabled;
otherwise open an issue requesting a private contact, without including exploit
details or private information.

仅支持套件 17 与 User 权限；校验 RAKP2/RAKP4，先验证 HMAC 再解密或检查 AES padding。
随机数和 IV 来自 OpenSSL RAND_bytes，标签使用 CRYPTO_memcmp 比较。校验会话 ID、请求身份和递增序号。
响应请求者地址字节与 ipmitool 1.8.19 一样不参与关联，单独回显错误不再拒绝；这减少了一项错误路由/诊断检查，
不取消认证。响应者地址、两个 LUN、netfn、命令、序号、校验和、连接对端、会话 ID、HMAC 与防重放检查仍保留。
单独调用 `decode_response` 只是编解码，不提供认证。交换过程中的认证、报文校验或传输错误会关闭会话。
后续的命令数据解码错误不一定关闭会话。请串行使用同一客户端，结果不确定时中止会话。
不提供匿名访问、自动降级或传输层重试。部分只读命令有明确的恢复规则，包括 CLI authcap 的一次回退和有界的 FRU 忙重读。

高层客户端提供设备/传感器/机箱只读诊断、有界 SDR/FRU/SEL 获取、会话管理及显式
Chassis Power Control（`00/02`）与 Identify（`00/04`）。FRU/SEL 限制总量与整体时长，
不修改清单或日志；不提供其他硬件写功能族或通用命令入口。底层 encode_request 仅生成字节，不发送。
仅访问明确授权的系统和隔离管理网络。只读请求仍可能产生日志、占用资源；UDP 对端过滤不能替代认证。
本仓库测试未使用真实 BMC 或真实凭据。

机箱电源控制和识别会改变设备状态：电源控制可关机、开机、断电重启、硬复位、触发诊断中断或请求 ACPI 软关机；
识别可激活、限时停止或强制识别。只能在另行明确授权的目标上确认权限和维护影响后使用。响应丢失时结果不确定，绝不自动重试；
Close Session 失败不能证明电源操作未执行。当前电源控制证据仅来自合成回环，不证明实机权限或生产安全。

本项目是实验性实现，未经过安全审计。主动对端可以利用 IPMI/RAKP 进行离线密码攻击，
请使用强且独立的凭据和可信管理网络。MoonBit 垃圾回收表示无法保证每份凭据/密钥副本及时清零。
禁止记录凭据、会话密钥、RAKP 认证材料、抓包、私有地址、序列号、GUID 或未脱敏日志。
客户端/密钥类型不派生 Show/Debug。

build.py 是构建时执行的只读依赖发现脚本，应像其他构建代码一样审查；它只读取已安装 pkg-config 元数据，
不下载、不安装、不输出环境变量。依赖和构建工具仍属于信任范围。
漏洞优先私密报告；若仓库未启用该功能，只公开请求私密联系方式，不公开漏洞细节或隐私。
