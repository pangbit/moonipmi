# moonipmi

[简体中文](README.zh-CN.md)

An experimental IPMI 2.0 / RMCP+ management client for MoonBit native applications,
with typed reads and explicit chassis power controls.
Protocol and session logic are written in MoonBit; a small C adapter calls
OpenSSL 3 for HMAC-SHA256, raw AES-CBC, constant-time comparison and secure randomness.

**Status: an early, tested subset, not a complete IPMI implementation.**
Earlier toolchains passed native builds on Linux and macOS and read-only exchanges with a synthetic loopback BMC. CI pins RC1 for the [offline review checks](docs/QUICKSTART.md#offline-review) on both platforms.
No real hardware BMC has been tested, and this is not a security-audited client.
Use only on explicitly authorised systems and isolated management networks.

## Quickstart

- Install the published `0.2.0` SDK in a new module and run an offline example. [Native SDK quickstart](docs/QUICKSTART.md).
- Run the offline example or view CLI help from the Mooncakes 0.2.0 ZIP or a package built from the current checkout. [Local package quickstart](docs/QUICKSTART.md#local-package).
- Follow a power supply through replacement using two in-memory CLI reads. The saved inventory example distinguishes a reported absence from an inaccessible presence sensor. [Offline asset inventory replay](examples/power_supply_replacement/README.md).
- Build the current Git checkout and try the synthetic BMC. [Read-only CLI walkthrough](docs/DEMO.md).

## Scope

The list below describes the current implementation. The [long-term protocol
target](docs/IPMITOOL_PARITY_PLAN.en.md#protocol-conformance-target) is full
IPMI v2.0 Rev. 1.1 (E7) conformance for host system management software (SMS)
and remote management clients. Matching ipmitool is a separate goal.

- Cipher suite **17 only**: RAKP-HMAC-SHA256 / HMAC-SHA256-128 / AES-CBC-128.
- User privilege; verified RAKP2 and RAKP4; no anonymous access or downgrade.
- Authenticate each packet **before** decryption; validate session, responder,
  LUN/netfn, command/sequence, checksums, lengths, padding and receive sequences.
  Like ipmitool 1.8.19, do not require the response requester address to echo `0x81`.
- A single connected UDP peer, one request in flight, per-exchange deadlines,
  no automatic retry, explicit close and immediate local abort.
  Use plain IPv4 rather than IPv4-mapped IPv6; mapped forms are rejected.
- Typed Device ID, Chassis Status and raw Sensor Reading commands.
- Stored self-test results, global enables, watchdog status and the power-on counter,
  with exact countdown/counter units. See [management reads](docs/MANAGEMENT.md).
- Device GUID with explicit/automatic encoding and bounded reads of six System Info strings.
  The `mc`/`bmc` `guid` and `getsysinfo` CLI matches reference text and defined failure behavior;
  signed-`char` and buffer-overflow boundaries remain explicit. See [identity reads](docs/IDENTITY.md).
- Channel information, volatile/nonvolatile channel policy and bounded IPMI/SOL cipher-list
  reads, without enabling algorithms or payloads. `channel info` and
  `channel getciphers` CLIs match reference text/CSV and first-12 display while
  retaining complete SDK results. See [channel reads](docs/CHANNEL.md).
- Per-user access/counts, lossless 16-byte names and bounded user enumeration with
  both reference scan rules. `user summary`, `user list` and `channel getaccess`
  CLIs provide reference text/CSV and matching read sequences for printable-ASCII
  names. See [user reads](docs/USERS.md).
- Current/ID/handle/slot session information and bounded enumeration, including
  LAN/serial layouts and retained reference differences. `session info active/all/id/handle`
  CLIs add reference text/CSV and handle low-byte truncation for valid layouts.
  See [session reads](docs/SESSIONS.md).
- Strict DCMI capability decoding and signed inlet/CPU/baseboard temperature reads.
  `dcmi discover` and `dcmi get_temp_reading` CLIs match defined reference text,
  completion diagnostics and request sequences, with bounded acquisition and
  explicit malformed-response differences. See [DCMI reads](docs/DCMI.md).
- Channel authentication capability queries and non-clearing LAN statistics,
  without changing session security. The `channel authcap` CLI matches reference
  text and its completion-only single fallback while the SDK retains its
  single-query default. See [network status](docs/NETWORK_STATUS.md).
- Selected IPv4 address/source, mask, MAC, gateway and VLAN reads, with per-parameter
  revision/error data and bounded combined reads. See [LAN IPv4 reads](docs/LAN_IPV4.md).
- Read stored IPv4 header and ARP settings with exact interval milliseconds and
  complete raw fields. [LAN IPv4 header and ARP reads](docs/LAN_IPV4_HEADER_ARP.md).
- Single or bounded combined acquisition of all 21 `lan print` parameter blocks,
  retaining raw values, including SNMP/ARP/authentication/cipher policy. The read-only
  `lan print`/`printconf` CLI follows reference field order and reports which channel
  check failed. It also reports privilege denials from skipped channels during
  automatic selection. Fields too short to decode safely produce explicit errors.
  See [LAN configuration acquisition](docs/LAN_CONFIGURATION.md).
- [Typed LAN cipher/lockout policy reads](docs/LAN_POLICY.md) decode counted IDs,
  fifteen fixed-suite privilege nibbles and threshold/intervals, retaining raw
  fields. These independent reads do not access SNMP; the CLI provides `lan print`.
- LAN alert destination count, single reads and bounded enumeration, with typed
  acknowledgement/retry and IPv4/MAC fields plus retained failed entries. See
  [LAN alert reads](docs/LAN_ALERTS.md).
- Automatic LAN channel selection within the connected BMC, linked to complete
  parameter acquisition, alert enumeration and non-clearing statistics. See
  [LAN channel discovery](docs/LAN_DISCOVERY.md).
- Chassis capabilities/restart cause, bounded basic FRU inventory and SEL records,
  SEL info preserves all version bytes; known restart descriptions match ipmitool 1.8.19.
  Restricted `fru print/list <id>`, `sel info` and `sel list` CLIs add reference
  text/CSV output and read-only allocation metadata. Reads have total size/count
  and whole-operation deadlines. See [diagnostics](docs/DIAGNOSTICS.md).
- Bounded SDR repository traversal, Full/Compact Sensor records, supported fixed
  engineering values, threshold/discrete states and units, plus restricted
  `sdr info`, `sdr list [all]`, `sensor list` and `sensor reading` CLIs for local
  sensors. `sensor list` combines fixed and standard `0x70` readings
  in CSV and includes readable fixed threshold settings.
  `sensor get` inspects one supported named Full or Compact record.
  Selected standard `0x70` dynamic readings and thresholds use explicit
  commands and matching per-value factors.
  See [SDR support](docs/SDR.md).
- Separate `sdr device-info` and `sdr device-record` reads for one addressed
  device's count or one complete record. For saved files from one device and batch,
  use [`sdr reassemble-device-chain --same-device-and-batch` or the SDK](docs/SDR.md#saved-device-sdr-chain)
  to check the record links offline.
  For saved central repository reads, [check an MRS1 chain and export its record bytes](docs/SDR.md#saved-central-sdr-chain).
  For two saved reports from the same device and LUN, use
  `before.compare(after, same_device_and_lun=true)` to compare their reported
  change indicators and counts, or use [`sdr compare-device-info` with two saved exchanges](docs/SDR.md#compare-saved-device-sdr-info).
  Both reports must use the same count scope.
  For a `DeviceRecords` report and a complete MDS1 chain from the same device and batch,
  `info.compare_chain_count(captures, same_device_and_batch=true)` returns both counts.
  Call `matches()` on the result to check equality, or run the offline CLI with the
  [packaged count example](docs/SDR.md#saved-device-sdr-count).
  Selected `sol status` and `sol config` reads report declarations
  without starting a serial session. See the [read-only checks](docs/READ_ONLY_VERIFICATION.md).

Chassis Power Control (`00/02`) and Identify (`00/04`) are the only implemented
state-changing commands. No other hardware-control writes, generic network command
API, general OEM command families, SOL activation or stream, FRU writes, SEL
mutation, bridging, IPMI 1.5, cipher negotiation, Kg override or automatic
reconnection. Session housekeeping and SDR reservations do not change hardware
configuration. OEM sensor conversion is unsupported.
Username/password lengths are 1..16/1..20 bytes.

## Build and test

The checkout targets MoonBit native with `moonc` 1.0.0-rc1 or later. CI pins
`1.0.0-rc1+3c0520448`. Use the [pinned installation command](docs/QUICKSTART.md)
together with a C compiler, **OpenSSL 3 development files**, `pkg-config` and
Python 3.

```sh
# macOS
brew install openssl@3 pkg-config
# Debian/Ubuntu (if not already installed)
sudo apt-get install libssl-dev pkg-config python3 build-essential

moon update
moon check --target native --deny-warn
moon build --target native --deny-warn --frozen
```

To run the same checks as this branch, follow the [offline review](docs/QUICKSTART.md#offline-review). It exercises in-memory inventory reads and imports the packaged SDK from a separate application.

### Native dependency configuration

`build.py` uses MoonBit's documented **experimental native prebuild configuration**
to discover OpenSSL through `pkg-config` and propagate `libcrypto` link settings.
It only reads installed metadata: no downloads, installation or environment logs.
On Homebrew macOS it can locate `openssl@3` automatically. Downstream users need
the same installed dependencies; they do **not** need machine paths or a custom
compiler wrapper in their manifest. This toolchain API may change; the CI pins
the compiler version. Use the native target for the SDK and its C stubs.
[Run the offline example in an independent module](docs/QUICKSTART.md).

If Moon prints `Legacy stdin JSON for prebuild script`, no build change is
needed. [Moon issues this notice when it reads the prebuild declaration](https://github.com/moonbitlang/moon/blob/454d7df/docs/dev/reference/modules-packages.md#L159-L163).
`build.py` does not read stdin. Keep it enabled so downstream applications
can link against OpenSSL 3.

## Use

The [management CLI with explicit chassis power controls](docs/CLI.md) builds
with `moon build cmd/moonipmi --target native`. It supports `lan print`/`printconf`,
`lan stats get [channel]` and `lan alert print [channel [destination]]`.
`lan6 print <channel> support` shows IPv4/IPv6 capabilities on an explicit channel.
`lan6 print <channel> enables` shows the configured addressing mode.
The `traffic_class`, `static_hops` and `flow_label` selectors show IPv6 header settings.
`lan6 print <channel> status` shows IPv6 address limits and DHCPv6/SLAAC support.
`lan6 print <channel> static_addr <index>` and `lan6 print <channel> dynamic_addr <index>`
show individual IPv6 address records.
[Try the addressing and IPv6 header configuration demos on a synthetic channel](docs/DEMO.md#lan6).

It also supports `mc getenables`,
`mc watchdog get` and `mc selftest` (also via `bmc`), and `chassis selftest`.
[`mc info` / `bmc info`](docs/MC_INFO_CLI.md) print complete normal Device ID
fields, manufacturer names from the selected IANA source and the fixed
reference's OEM product names. `mc`/`bmc` `guid` and `getsysinfo` provide reference
identity text, block handling and completion behavior, including uppercase hex for
unknown codes. The 831-record product table retains its BSD
[notice and license](licenses/ipmitool-BSD.txt); full default IANA data remains absent.
Self-test commands read stored results with their distinct reference text/exits.
`chassis status`, `chassis power status` and `power status` expose complete normal
status text through one existing read. Explicit `chassis power` and `power` actions
implement on/off/cycle/reset/diag/soft with reference output and close behavior.
`chassis poh` exposes the reference power-on-hours text and single-precision rounding.
`chassis identify` accepts an interval in seconds (`0` turns identification off)
or `force`. Omitting the argument uses the 15-second default. The CLI rejects
an explicit empty string (`""`) before connecting.
`sdr info` prints repository metadata. `sdr list [all]` provides CSV for
local Full/Compact sensors. `sensor list` also includes standard
dynamic Full analog readings and readable fixed threshold settings. Unreadable
samples and completion-only factor failures stay in the list as `na`.
`sdr list full` and `sdr list compact` select
one record type and offer text or `-c` CSV. `sdr elist [full|compact]` shows the sensor
number, entity, status and analog reading or asserted events. Without a selector
it lists both sensor types in repository order. `sdr list event` and
`sdr elist event` print Event-Only metadata in text or CSV without polling sensors.
For a whole-system inventory, `sdr elist all` also includes Event-Only records and
generic device, FRU and management controller locators. Use `-c sdr elist all > inventory.csv`
to save the reference CSV format. Only Full and Compact sensors are polled.
`sdr dump <new-file>` saves the central repository's raw records for offline
inspection with `sdr readraw`. The export reads only repository metadata.
Use `sdr elist generic`, `sdr elist fru` or `sdr elist mcloc` to list one kind
of locator using only SDR repository metadata.
Use `sdr type Fan` to group Full, Compact and Event-Only fan records in repository order.
`-c sdr type Fan` produces CSV and polls only matching Full and Compact sensors.
Listings expand a [local shared Compact record](docs/SDR.md#shared-compact-members)
into separately named and read members.
`sdr get`, `sensor get` and `sensor reading` search up to 1024 SDR records
within ten seconds. Ordinary names match the first exact, case-sensitive
entry in repository order. Listing commands retain their 64-record limit.
Central and Device SDR walks and SEL lists reject a zero next-record ID
before it can restart the traversal at the first record.
`sensor reading <id>...`
provides named analog readings in reference text or CSV form. `sensor get <name>`
shows one supported local, unshared Full analog threshold or Compact discrete
sensor, with named threshold sources where applicable. Threshold writes
are not supported. `fru print` lists the built-in FRU when supported and local logical FRUs
named in the SDR repository, including their product serial numbers and asset tags.
Locator headings support printable ASCII and Latin-1.
`fru print/list <id>` renders BCD Plus, printable and packed 6-bit ASCII fields,
and shows binary fields in hexadecimal. The `fru print` asset list and the saved inventory views
(`fru decode` and `fru reassemble`) label binary Product Serial and Product Asset Tag fields `(raw hex)`.
`fru read <id> <new-file>` saves one complete local FRU image for offline
`fru decode` or `fru compare-identity`.
`sel info` and `sel list` provide allocation metadata and
restricted threshold/discrete/OEM output. `sel writeraw <new-file>` saves the
original SEL records in repository order for offline review. `sel elist` never
looks up an SDR label for reserved sensor number `0xff`. List timestamps at
`0x20000000` use GMT, matching ipmitool 1.8.19 even outside UTC.
In saved logs, `sel readraw <file>` shows the
standard sensor type name alongside its code for revision-4 events, such as
`Entity Presence` for `0x25`. Redundancy events distinguish degradation from a fully
redundant state (offset `0x06`) or a non-redundant state (`0x07`).
For an ipmitool 1.8.19 archive, see [the OEM manufacturer field in imported SEL files](docs/DIAGNOSTICS.md#ipmitool-sel-migration).
`sel time get` reads the BMC's SEL clock.
Cross-device discovery, full encodings/event tables and FRU/SEL device writes remain unsupported. `user summary`, `user list` and `channel getaccess` add reference
user/access output, both enumeration modes and matching read sequences for
printable-ASCII names; control/non-ASCII names and account changes are excluded.
`channel info` and `channel getciphers <ipmi|sol>` add reference channel/access
and cipher-list text/CSV, including the reference's first-12 display limit while
preserving all records in the SDK. `session info active/all/id/handle` adds
reference text/CSV for valid session layouts and handle low-byte truncation.
`channel authcap` adds reference capability output and one completion-only
fallback without changing the SDK's single-query default or authenticated role.
[`dcmi discover` and `dcmi get_temp_reading`](docs/DCMI.md) add capability text,
signed temperatures and completion-only entity skips with reference pagination.
`dcmi asset_tag` reads the platform's stored asset label and preserves the raw tag in the SDK.
`dcmi get_mc_id_string` reads the controller name reported for DHCP discovery.
`dcmi power reading` reads the optional system input power statistics in mode 01.
`dcmi power get_limit` reports whether a cap is active and shows any settings
returned by the controller. See [DCMI power limits](docs/DCMI.md#reported-power-limit).
`chassis policy list` and its [typed query API](docs/POWER_RESTORE_POLICIES.md)
list supported restore policies using the fixed NO_CHANGE request.
`chassis restart_cause` [prints the stored cause](docs/RESTART_CAUSE_CLI.md),
including reserved-value text, without initiating a restart.
The library also provides [boot-parameter reads and complete Boot Flags decoding](docs/BOOT_OPTIONS.md);
the [parameter-5 Boot Flags CLI](docs/BOOT_FLAGS_CLI.md) is available through
`chassis bootparam get 5 [set-selector]`, and [boot state parameters 0..4](docs/BOOT_STATE_CLI.md)
use the same read-only command. [Parameter 6 Boot Initiator Info](docs/BOOT_INITIATOR_CLI.md)
adds channel/session/time output. The [mailbox block SDK](docs/BOOT_MAILBOX.md)
reads parameter 7 as binary data, including block-zero IANA numbers. The
[explicit mailbox hex CLI](docs/BOOT_MAILBOX_CLI.md) adds `bootparam get 7` and
`bootmbox get block n`. [IANA names](docs/IANA_NAMES.md) use the user then configured
system registry, with an optional `IPMI_IANA_FILE` override. Full registry supply,
failure behavior, mailbox text and enumeration remain incomplete.
It includes automatic LAN channel
selection, reference status text and environment
credentials (`-E`). Other commands/options and full CLI parity remain incomplete.
Numeric options accept reference decimal/octal/hex forms; underscores and repeated
base prefixes are rejected.

Import `pangbit/moonipmi` with alias `ipmi`. Inside an async function, with an
explicitly authorised peer address and credentials supplied by your application:

```moonbit
let client = @ipmi.Client::connect(addr, username, password, timeout_ms=2000)
defer client.abort()
let device = client.read(GetDeviceId).device_id()
client.close()
```

In the current checkout, `DeviceId` also exposes `provides_device_sdrs` and the
`additional_device_support` bitmask (bits 7..0: chassis, bridge, IPMB event generator,
event receiver, FRU, SEL, SDR repository, sensor). Chassis helpers name the common
intrusion/lockout/drive/cooling flags; raw historical events and optional panel
metadata remain available. For a sensor, use `reading.usable_raw_reading()` instead
of assuming its raw byte is meaningful: unavailable or disabled-scanning results
return `None`, not zero. Disabling event messages alone does not invalidate the
read. For discovery and engineering values, use `client.sdr_records()`,
`record.sensor()`, `client.read_sensor(sensor)`, then `sensor.value(reading)`,
`state(reading)` and `unit()`. Value/status enums distinguish missing and unsupported
results from numeric zero. Check `sensor.read_support()` before attempting a read.
The [SDR example and limits](docs/SDR.md) include real ipmitool `sdr`/`sensor`
commands against the same synthetic repository.

Use `sdr decode-reading` to replay saved Full or Compact sensor readings with
ASCII, packed six-bit ASCII or BCD Plus identifiers. Saved thresholds, calibration
and event settings use the same packed lengths. `fru inspect-slot` accepts packed
identifiers on unshared presence records. [Saved sensor readings](docs/SDR.md).

For saved SSIF reads, `host decode-ssif-sdr` decodes one complete SDR from a single-part or multipart reply and reports command failures by completion code. [Saved SSIF reads](docs/HOST_INTERFACE.md).

A completion-code failure is returned as `Response.completion_code`; typed
successful-result decoders reject it. Network, framing, authentication or replay
failures close the client, preventing uncertain retransmissions. `abort()` is
idempotent and sends nothing; after it, the BMC session may remain until timeout.
Install the published SDK with `moon add pangbit/moonipmi@0.2.0`. See the
[SDK migration notes](CHANGELOG.md#sdk-020-migration) and the
[local ZIP quickstart](docs/QUICKSTART.md#local-package).
In 0.1.0, use plain IPv4: mapped IPv6 forms can bypass non-peer destination checks.
To reproduce that earlier release, use `moon add pangbit/moonipmi@0.1.0`.
Run the [read-only loopback CLI demo](docs/DEMO.md) from a Git source checkout.

## Design, evidence and references

See the [three use scenarios](docs/SCENARIOS.md), [reproducible demo](docs/DEMO.md),
[client comparison](docs/COMPARISON.md),
[read-only verification map](docs/READ_ONLY_VERIFICATION.md),
[scope/evidence](docs/STATUS.md),
[security](SECURITY.md), and
[contributing](CONTRIBUTING.md). Run `moon info` / `moon doc` for API documentation.

The protocol source is the **IPMI v2.0 specification**, especially §13 RMCP+,
§20.1 Get Device ID, §28.2 Get Chassis Status, §33 SDR Repository,
§35.14 Get Sensor Reading and §43 Sensor Data Records.
Tests for the implemented read-only, SDR and diagnostics subset use a separately built
[ipmitool 1.8.19](https://github.com/ipmitool/ipmitool/tree/19d78782d795d0cf4ceefe655f616210c9143e62) (BSD-3-Clause).
The Mooncakes package excludes ipmitool binaries and includes the adapted OEM product-name table
with its [copyright notice and license](licenses/ipmitool-BSD.txt).
The auxiliary comparison implementation is [bougou/go-ipmi](https://github.com/bougou/go-ipmi),
Apache-2.0, reviewed at
[`d4fb9c6`](https://github.com/bougou/go-ipmi/tree/d4fb9c6923cb22f7e3c982590e57f1f2c3b58ce6).
It is a reference, not a runtime dependency or endorsement. The pinned reference
BMC hardcodes response requester address `0x20` rather than echoing `0x81`.
moonipmi now tolerates that field like ipmitool, without a compatibility flag.
Both clients read Device ID and Chassis Status; both receive completion `0xc1`
for Get Sensor Reading from that reference. **Full three-read interoperability
with that go-ipmi BMC remains unverified.** Separately, all three clients pass
the common Python fixture's three-read matrix with status boundaries and two
error classes. The address-only change does not copy ipmitool's tolerance of
other malformed fields. See [policy, risks and comparison](docs/COMPARISON.md),
[evidence and limitations](docs/STATUS.md) and [NOTICE](NOTICE).
These are validation tools, not runtime dependencies. The requester-address
compatibility change shipped in 0.2.0. Mooncakes 0.1.0 retains the original check.

Apache-2.0. Personally maintained; APIs may change before the first stable release.
