///|
test "CLI parses explicit and automatic LAN statistics invocation" {
  guard invocation([
      "-cE", "-H127.0.0.1", "-p", "0x26f", "-Utester", "-Ilanplus", "-C0x11", "-LUSER+",
      "-N1", "-R1", "--", "lan", "stats", "get", "016",
    ])
    is Read(options, Statistics) else {
    fail("expected statistics")
  }
  assert_eq(options.host, "127.0.0.1")
  assert_eq(options.port, 623)
  assert_eq(options.username, "tester")
  assert_eq(options.exchange_timeout_ms, 1000)
  assert_eq(options.channel, Some(14))
  guard invocation(["-E", "-H", "::1", "-U", "tester", "lan", "stats", "get"])
    is Read(auto, Statistics) else {
    fail("expected automatic statistics")
  }
  assert_eq(auto.channel, None)
  assert_eq(auto.port, 623)
  assert_eq(auto.exchange_timeout_ms, 2000)
}

///|
test "CLI rejects mutations and unsupported connection policy before connecting" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for
    args in [
      ["lan", "stats", "clear"],
      ["lan", "stats", "get", "0"],
      ["lan", "stats", "get", "15"],
      ["lan", "stats", "get", "1", "extra"],
      ["lan", "alert", "set", "1", "0", "ipaddr", "192.0.2.1"],
      ["lan", "alert", "print", "0"],
      ["lan", "alert", "print", "1", "256"],
      ["lan", "alert", "print", "1", "0", "extra"],
      ["mc", "setenables", "event_msg=on"],
      ["mc", "watchdog", "set", "timeout=60"],
      ["mc", "watchdog", "reset"],
      ["bmc", "watchdog", "off"],
      ["mc", "reset", "cold"],
      ["-C3", "lan", "stats", "get"],
      ["-LADMINISTRATOR", "lan", "stats", "get"],
      ["-R2", "lan", "stats", "get"],
      ["-N0", "lan", "stats", "get"],
      ["-Psecret", "lan", "stats", "get"],
      ["-H"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else { fail("unsupported invocation was accepted") }
  }
}

///|
test "CLI parses GUID modes and reference fallback" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for name in ["mc", "bmc"] {
    for
      (args, expected) in [
        (["guid"], "auto"),
        (["guid", "rfc"], "rfc"),
        (["guid", "dump"], "dump"),
        (["guid", "unknown", "ignored"], "unknown"),
      ] {
      guard invocation(prefix + [name] + args)
        is Read(options, DeviceGuid(mode)) else {
        fail("expected GUID read")
      }
      assert_eq(options.channel, None)
      assert_eq(mode, expected)
    }
  }
}

///|
test "CLI parses controller GUID separately from system GUID and rejects extra arguments" {
  let prefix = ["-E", "-Hfixture.invalid", "-Utester"]
  for group in ["mc", "bmc"] {
    guard invocation(prefix + [group, "controller-guid"]) is Read(_, ControllerGuid) else {
      fail("expected explicit controller GUID request")
    }
  }
  for args in [
    ["mc", "controller-guid", "dump"],
    ["-c", "bmc", "controller-guid"],
  ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}

///|
test "CLI parses System Info names help and missing arguments" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for
    name in [
      "system_fw_version", "system_name", "primary_os_name", "os_name", "delloem_os_version",
      "delloem_url", "help", "invalid", "",
    ] {
    for command in ["mc", "bmc"] {
      guard invocation(
          prefix +
          [command, "getsysinfo"] +
          (if name.is_empty() { [] } else { [name] }),
        )
        is Read(options, SystemInfo(actual)) else {
        fail("expected System Info read")
      }
      assert_eq(options.channel, None)
      assert_eq(actual, name)
    }
  }
  let result = Ok(
    invocation(prefix + ["mc", "setsysinfo", "system_name", "value"]),
  ) catch {
    error => Err(error)
  }
  guard result is Err(_) else { fail("System Info write was accepted") }
}

///|
test "CLI parses read-only management commands and reference alias" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for name in ["mc", "bmc"] {
    guard invocation(prefix + [name, "info", "ignored", "not-a-channel"])
      is Read(info, DeviceInfo) else {
      fail("expected device identity read")
    }
    assert_eq(info.channel, None)
    guard invocation(prefix + [name, "getenables", "ignored", "not-a-channel"])
      is Read(enables, Enables) else {
      fail("expected global enables read")
    }
    assert_eq(enables.channel, None)
    guard invocation(prefix + [name, "watchdog", "get", "ignored"])
      is Read(watchdog, Watchdog) else {
      fail("expected watchdog read")
    }
    assert_eq(watchdog.channel, None)
  }
}

///|
test "CLI permits only an explicit reported ACPI read" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  for name in ["mc", "bmc"] {
    guard invocation(prefix + [name, "acpi", "get"]) is Read(options, ReportedAcpiPowerState) else {
      fail("expected the controller's reported ACPI state")
    }
    assert_eq(options.channel, None)
  }
  for args in [
    ["mc", "acpi"], ["mc", "acpi", "set"], ["mc", "acpi", "get", "1"],
  ] {
    let result = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unsupported ACPI arguments accepted") }
  }
}

///|
test "CLI auxiliary status requires one explicit standard selector" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  let choices : Array[(String, @ipmi.SelAuxiliaryLog)] = [
    ("mca", MachineCheckLog), ("oem1", OemLogOne), ("oem2", OemLogTwo),
  ]
  for (name, selected) in choices {
    guard invocation(prefix + ["sel", "aux-info", name])
      is Read(_, SelAuxiliaryInfo(kind)) else {
      fail("expected auxiliary metadata read")
    }
    assert_eq(kind, selected)
  }
  for args in [
    ["sel", "aux-info"], ["sel", "aux-info", "0"], ["sel", "aux-info", "oem3"],
    ["sel", "aux-info", "mca", "clear"], ["sel", "aux-set", "mca"],
  ] {
    let result = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unsupported auxiliary log invocation accepted") }
  }
}

///|
test "CLI reported event receiver permits get without address or setter" {
  let options = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(options + ["sel", "receiver", "get"]) is Read(_, SelEventReceiver) else {
    fail("expected one Event Receiver read")
  }
  for args in [
    ["sel", "receiver"], ["sel", "receiver", "set"],
    ["sel", "receiver", "get", "0x20"], ["sel", "receiver", "verify"],
  ] {
    let result = Ok(invocation(options + args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unsupported receiver invocation accepted") }
  }
}

///|
test "CLI FRU busy restart requires one explicit nonreserved device ID" {
  let opts = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(opts + ["fru", "retry-busy", "0x0a"])
    is Read(_, FruRetryBusy(10)) else {
    fail("expected one explicit FRU ID")
  }
  for args in [
    ["fru", "retry-busy"], ["fru", "retry-busy", "0xff"],
    ["fru", "retry-busy", "all"], ["fru", "retry-busy", "0", "extra"],
  ] {
    let result = Ok(invocation(opts + args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("invalid FRU restart arguments accepted") }
  }
}

///|
test "CLI chassis capabilities has a separate read without destination or setters" {
  let opts = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(opts + ["chassis", "capabilities"]) is Read(_, ChassisCapabilities) else {
    fail("expected exactly the capabilities read")
  }
  for args in [
    ["chassis", "capabilities", "0x20"],
    ["chassis", "capabilities", "set"], ["chassis", "set-capabilities"],
  ] {
    let result = Ok(invocation(opts + args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected chassis capabilities invocation") }
  }
}

///|
test "CLI FRU area metadata accepts one local nonreserved ID only" {
  let opts = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(opts + ["fru", "info", "0xfe"]) is Read(_, FruAreaInfo(254)) else {
    fail("expected an explicit FRU inventory metadata read")
  }
  for args in [
    ["fru", "info"], ["fru", "info", "0xff"], ["fru", "info", "all"],
    ["fru", "info", "0", "extra"],
  ] {
    let result = Ok(invocation(opts + args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected FRU info invocation") }
  }
}

///|
test "CLI supports a SOL status read without instance or mutation options" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sol", "status"]) is Read(_, SolStatus) else {
    fail("expected one read-only SOL status query")
  }
  for args in [
    ["sol", "status", "1"],
    ["sol", "activate"],
    ["sol", "deactivate"],
    ["-c", "sol", "status"],
  ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}

///|
test "CLI supports only explicit read-only SOL configuration fields" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sol", "config", "0x0e", "enabled"]) is Read(_, SolConfiguration(14, SolEnabled)) else {
    fail("expected one SOL enable setting query")
  }
  guard invocation(prefix + ["sol", "config", "11", "buffering"]) is Read(_, SolConfiguration(11, SolBuffering)) else {
    fail("expected one SOL buffering query")
  }
  guard invocation(prefix + ["sol", "config", "1", "retries"]) is Read(_, SolConfiguration(1, SolRetries)) else {
    fail("expected one SOL retry setting query")
  }
  guard invocation(prefix + ["sol", "config", "1", "nonvolatile-bit-rate"]) is Read(_, SolConfiguration(1, SolRateNonvolatile)) else {
    fail("expected the persistent SOL rate field")
  }
  guard invocation(prefix + ["sol", "config", "14", "volatile-bit-rate"]) is Read(_, SolConfiguration(14, SolRateVolatile)) else {
    fail("expected the volatile SOL rate field")
  }
  for args in [
    ["sol", "config", "1"],
    ["sol", "config", "0", "enabled"],
    ["sol", "config", "12", "enabled"],
    ["sol", "config", "13", "enabled"],
    ["sol", "config", "15", "enabled"],
    ["sol", "config", "1", "authentication"],
    ["sol", "config", "1", "enabled", "yes"],
    ["-c", "sol", "config", "1", "buffering"],
  ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}

///|
test "CLI channel payload support accepts an explicit nonreserved selector" {
  let opts = ["-E", "-Hfixture.invalid", "-Ufixture"]
  for (label, expected) in [("0", 0), ("11", 11), ("0x0e", 14), ("15", 15)] {
    guard invocation(opts + ["channel", "payload-support", label])
      is Read(_, ChannelPayloadSupport(channel)) else {
      fail("expected one reported payload-support read")
    }
    assert_eq(channel, expected)
  }
  for args in [
    ["channel", "payload-support"], ["channel", "payload-support", "12"],
    ["channel", "payload-support", "13"], ["channel", "payload-support", "16"],
    ["channel", "payload-support", "1", "activate"],
  ] {
    let result = Ok(invocation(opts + args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("invalid payload support invocation accepted") }
  }
}

///|
test "CLI channel payload format version selects only standard IPMI or SOL" {
  let opts = ["-E", "-Hfixture.invalid", "-Ufixture"]
  let command = ["channel", "payload-version"]
  guard invocation(opts + command + ["0x0e", "ipmi"])
    is Read(_, ChannelPayloadVersion(14, IpmiMessaging)) else {
    fail("expected a reported IPMI format version")
  }
  guard invocation(opts + command + ["0", "sol"])
    is Read(_, ChannelPayloadVersion(0, SerialOverLan)) else {
    fail("expected a reported SOL format version")
  }
  for args in [
    ["1"], ["1", "oem"], ["1", "all"], ["12", "sol"], ["13", "ipmi"],
    ["1", "ipmi", "activate"],
  ] {
    let result = Ok(invocation(opts + command + args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("invalid payload version invocation accepted") }
  }
}

///|
test "CLI distinguishes MC and chassis stored self-test reads" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for name in ["mc", "bmc", "chassis"] {
    guard invocation(prefix + [name, "selftest", "ignored", "not-a-channel"])
      is Read(options, SelfTest(chassis~)) else {
      fail("expected stored self-test read")
    }
    assert_eq(chassis, name == "chassis")
    assert_eq(options.channel, None)
  }
}

///|
test "CLI accepts chassis status and explicit power controls" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["chassis", "status", "ignored", "not-a-channel"])
    is Read(status, ChassisStatus(power_only=false)) else {
    fail("expected full chassis status")
  }
  assert_eq(status.channel, None)
  for command in [["chassis", "power", "status"], ["power", "status"]] {
    guard invocation(prefix + command + ["reset", "off"])
      is Read(power, ChassisStatus(power_only=true)) else {
      fail("expected read-only power status")
    }
    assert_eq(power.channel, None)
  }
  for
    (args, expected) in [
      (["chassis", "power"], "help"),
      (["chassis", "power", "on"], "on"),
      (["chassis", "power", "reset"], "reset"),
      (["power"], "help"),
      (["power", "off"], "off"),
      (["power", "cycle", "ignored"], "cycle"),
      (["power", "acpi"], "acpi"),
    ] {
    guard invocation(prefix + args) is Read(options, PowerControl(actual)) else {
      fail("expected power control")
    }
    assert_eq(options.channel, None)
    assert_eq(actual, expected)
  }
}

///|
test "CLI parses SDR info and sensor list reads" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["sdr", "list", "all"])
    is Read(all_options, SdrList(All)) else {
    fail("expected explicit SDR list all")
  }
  assert_eq(all_options.channel, None)
  for (extra, csv) in [([], false), (["-c"], true)] {
    guard invocation(prefix + extra + ["sdr", "list"])
      is Read(options, SdrList(Sensors)) else {
      fail("expected default Full and Compact SDR list")
    }
    assert_eq(options.channel, None)
    assert_eq(options.csv, csv)
    guard invocation(prefix + extra + ["sdr", "list", "full"])
      is Read(options, SdrList(Full)) else {
      fail("expected Full SDR list")
    }
    assert_eq(options.channel, None)
    assert_eq(options.csv, csv)
    guard invocation(prefix + extra + ["sdr", "list", "compact"])
      is Read(options, SdrList(Compact)) else {
      fail("expected Compact SDR list")
    }
    assert_eq(options.channel, None)
    assert_eq(options.csv, csv)
    guard invocation(prefix + extra + ["sdr", "elist", "compact"])
      is Read(options, SdrExtendedList(Compact)) else {
      fail("expected extended Compact SDR list")
    }
    assert_eq(options.channel, None)
    assert_eq(options.csv, csv)
    guard invocation(prefix + extra + ["sdr", "elist", "full"])
      is Read(options, SdrExtendedList(Full)) else {
      fail("expected extended Full SDR list")
    }
    assert_eq(options.csv, csv)
    guard invocation(prefix + extra + ["sdr", "elist"])
      is Read(options, SdrExtendedList(Sensors)) else {
      fail("expected extended Full and Compact SDR list")
    }
    assert_eq(options.csv, csv)
    guard invocation(prefix + extra + ["sdr", "elist", "all"])
      is Read(options, SdrExtendedList(All)) else {
      fail("expected complete extended SDR list")
    }
    assert_eq(options.csv, csv)
    guard invocation(prefix + extra + ["sdr", "elist", "generic"])
      is Read(options, SdrMetadataList(GenericLocators)) else {
      fail("expected generic SDR locator list")
    }
    assert_eq(options.channel, None)
    assert_eq(options.csv, csv)
    for (action, expected) in [("list", false), ("elist", true)] {
      guard invocation(prefix + extra + ["sdr", action, "event"])
        is Read(options, SdrMetadataList(EventOnly(extended~))) else {
        fail("expected Event-Only listing")
      }
      assert_eq(extended, expected)
      assert_eq(options.csv, csv)
    }
  }
  guard invocation(prefix + ["sdr", "info", "ignored"])
    is Read(options, SdrInfo) else {
    fail("expected SDR info")
  }
  assert_eq(options.channel, None)
  guard invocation(prefix + ["sensor", "list"]) is Read(options, SensorList) else {
    fail("expected sensor list")
  }
  assert_eq(options.channel, None)
  assert_eq(options.csv, false)
  for
    (tail, expected) in [
      ([], []),
      (["help"], ["help"]),
      (["help", "Temp"], ["help", "Temp"]),
      (["Temp", "Voltage"], ["Temp", "Voltage"]),
    ] {
    guard invocation(prefix + ["sensor", "reading"] + tail)
      is Read(options, SensorReading(names)) else {
      fail("expected sensor reading")
    }
    assert_eq(names, expected)
    assert_eq(options.channel, None)
    assert_eq(options.csv, false)
  }
  guard invocation(prefix + ["-c", "sensor", "reading", "Temp"])
    is Read(options, SensorReading(names)) else {
    fail("expected CSV sensor reading")
  }
  assert_eq(names, ["Temp"])
  assert_eq(options.csv, true)
  for
    args in [
      ["sdr", "list", "generic"],
      ["sdr", "list", "event", "all"],
      ["sdr", "list", "compact", "all"],
      ["sdr", "fill", "sensors"],
      ["sensor", "thresh", "Temp", "upper", "80"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported SDR/sensor command was accepted: \{args.join(" ")}")
    }
  }
}

///|
test "CLI parses local FRU inventory and explicit reads" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for name in ["print", "list"] {
    guard invocation(prefix + ["fru", name, "0x0", "ignored"])
      is Read(options, FruPrint(argument)) else {
      fail("expected explicit FRU read")
    }
    assert_eq(argument, "0x0")
    assert_eq(options.channel, None)
  }
  guard invocation(prefix + ["fru", "print", "help"])
    is Read(_, FruPrint(argument)) else {
    fail("expected FRU help")
  }
  assert_eq(argument, "help")
  guard invocation(prefix + ["fru", "print"]) is Read(_, FruPrintAll) else {
    fail("expected the local FRU asset list")
  }
  guard invocation(prefix + ["fru", "read", "0x0a", "inventory backup.bin"])
    is Read(options, FruRead(b'\x0a', "inventory backup.bin")) else {
    fail("expected an explicit local FRU image export")
  }
  assert_eq(options.channel, None)
  guard invocation(prefix + ["fru", "power", "0xfe"])
    is Read(options, FruPower(b'\xfe')) else {
    fail("expected the explicit FRU power read")
  }
  assert_eq(options.channel, None)
  guard invocation(prefix + ["fru", "rails", "0"])
    is Read(options, FruRails(b'\x00')) else {
    fail("expected the explicit FRU rails read")
  }
  assert_eq(options.channel, None)
  for
    args in [
      ["fru"],
      ["fru", "list"],
      ["fru", "power"],
      ["fru", "power", "255"],
      ["fru", "power", "256"],
      ["fru", "power", "0", "1"],
      ["fru", "rails"],
      ["fru", "rails", "0xff"],
      ["fru", "rails", "-1"],
      ["fru", "rails", "1", "2"],
      ["fru", "read", "0"],
      ["fru", "read", "0", ""],
      ["fru", "read", "0xff", "inventory.bin"],
      ["fru", "read", "0", "inventory.bin", "extra"],
      ["fru", "write", "0", "inventory.bin"],
      ["fru", "internaluse", "info", "0"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported FRU invocation was accepted")
    }
  }
}

///|
test "CLI parses SEL reads and rejects mutations" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for args in [["sel"], ["sel", "info"], ["sel", "info", "ignored"]] {
    guard invocation(prefix + args) is Read(options, SelInfo) else {
      fail("expected SEL information")
    }
    assert_eq(options.channel, None)
  }
  guard invocation(prefix + ["-c", "sel", "list"])
    is Read(options, SelList(All, extended=false)) else {
    fail("expected SEL list")
  }
  assert_eq(options.channel, None)
  assert_eq(options.csv, true)
  guard invocation(prefix + ["sel", "list", "first", "2"])
    is Read(_, SelList(First(2), extended=false)) else {
    fail("expected SEL prefix")
  }
  guard invocation(prefix + ["sel", "elist", "last", "0"])
    is Read(_, SelList(Last(0), extended=true)) else {
    fail("expected SEL tail")
  }
  guard invocation(prefix + ["sel", "list", "2"])
    is Read(_, SelList(First(2), extended=false)) else {
    fail("expected positional SEL prefix")
  }
  guard invocation(prefix + ["sel", "elist", "-2"])
    is Read(_, SelList(Last(2), extended=true)) else {
    fail("expected positional SEL tail")
  }
  guard invocation(prefix + ["-c", "sel", "get", "0xfffe"])
    is Read(options, SelGet(65534)) else {
    fail("expected an exact SEL record")
  }
  assert_eq(options.csv, true)
  assert_eq(options.channel, None)
  guard invocation(prefix + ["sel", "writeraw", "records file.bin"])
    is Read(options, SelWriteRaw("records file.bin")) else {
    fail("expected a read-only local SEL export")
  }
  assert_eq(options.channel, None)
  guard invocation(prefix + ["sel", "time", "get"]) is Read(options, SelTimeGet) else {
    fail("expected SEL clock read")
  }
  assert_eq(options.channel, None)
  guard invocation(prefix + ["sel", "time", "utc-offset"])
    is Read(options, SelTimeUtcOffset) else {
    fail("expected SEL clock UTC offset read")
  }
  assert_eq(options.channel, None)
  for
    args in [
      ["sel", "clear"],
      ["sel", "delete", "1"],
      ["sel", "time", "set", "01/01/24"],
      ["sel", "time", "utc-offset", "60"],
      ["sel", "time", "set-utc-offset", "60"],
      ["sel", "add", "events.txt"],
      ["sel", "writeraw"],
      ["sel", "writeraw", ""],
      ["sel", "writeraw", "records.bin", "extra"],
      ["sel", "list", "first"],
      ["sel", "list", "last", "-1"],
      ["sel", "list", "first", "2147483648"],
      ["sel", "list", "last", "1", "2"],
      ["sel", "elist", "last"],
      ["sel", "get"],
      ["sel", "get", "0"],
      ["sel", "get", "0xffff"],
      ["sel", "get", "1", "2"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported SEL invocation was accepted")
    }
  }
}

///|
test "CLI parses read-only SDR hysteresis with one exact name" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "hysteresis", "Outlet Temp"])
    is Read(_, SdrHysteresis("Outlet Temp")) else {
    fail("expected one explicit sensor")
  }
  for
    args in [
      ["sdr", "hysteresis"],
      ["sdr", "hysteresis", "a", "b"],
      ["sdr", "sethysteresis", "a"],
    ] {
    let rejected = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard rejected is Err(_) else {
      fail("invalid hysteresis invocation accepted")
    }
  }
}

///|
test "CLI parses read-only SDR event enables without a setter" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "event-enables", "Outlet Temp"])
    is Read(_, SdrEventEnables("Outlet Temp")) else {
    fail("expected one explicit sensor")
  }
  for
    args in [
      ["sdr", "event-enables"],
      ["sdr", "event-enables", "sensor", "on"],
      ["sdr", "set-event-enables", "sensor"],
    ] {
    let rejected = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard rejected is Err(_) else {
      fail("invalid event-enable invocation accepted")
    }
  }
}

///|
test "CLI parses read-only SDR event status without re-arming" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "event-status", "Outlet Temp"])
    is Read(_, SdrEventStatus("Outlet Temp")) else {
    fail("expected one explicit sensor")
  }
  for
    args in [
      ["sdr", "event-status"],
      ["sdr", "event-status", "sensor", "reset"],
      ["sdr", "event-rearm", "sensor"],
    ] {
    let rejected = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard rejected is Err(_) else {
      fail("invalid event status invocation accepted")
    }
  }
}

///|
test "CLI parses read-only SDR sensor type without changing it" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "sensor-type", "Outlet Temp"])
    is Read(_, SdrReportedType("Outlet Temp")) else {
    fail("expected one explicit sensor")
  }
  for
    args in [
      ["sdr", "sensor-type"],
      ["sdr", "sensor-type", "sensor", "0x01"],
      ["sdr", "set-sensor-type", "sensor", "0x01"],
    ] {
    let rejected = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard rejected is Err(_) else {
      fail("invalid sensor type invocation accepted")
    }
  }
}

///|
test "CLI parses read-only SDR factors with a single raw sample" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "factors", "Outlet Temp", "0xff"])
    is Read(_, SdrFactors("Outlet Temp", b'\xff')) else {
    fail("expected one name and one raw byte")
  }
  for
    args in [
      ["sdr", "factors", "sensor"],
      ["sdr", "factors", "sensor", "-1"],
      ["sdr", "factors", "sensor", "256"],
      ["sdr", "factors", "sensor", "0", "255"],
    ] {
    let rejected = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard rejected is Err(_) else {
      fail("invalid factors invocation accepted")
    }
  }
}

///|
test "CLI parses read-only SDR dynamic value as an explicit sensor read" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "dynamic-value", "Outlet Temp"])
    is Read(_, SdrDynamicValue("Outlet Temp")) else {
    fail("expected one explicit sensor")
  }
  for
    args in [
      ["sdr", "dynamic-value"],
      ["sdr", "dynamic-value", "sensor", "all"],
    ] {
    let rejected = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard rejected is Err(_) else {
      fail("invalid dynamic-value invocation accepted")
    }
  }
}

///|
test "CLI parses SDR dynamic thresholds without measurement or mutation options" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "dynamic-thresholds", "Outlet Temp"])
    is Read(_, SdrDynamicThresholds("Outlet Temp")) else {
    fail("expected one explicit standard dynamic threshold sensor")
  }
  for args in [
    ["sdr", "dynamic-thresholds"],
    ["sdr", "dynamic-thresholds", ""],
    ["sdr", "dynamic-thresholds", "sensor", "set"],
  ] {
    let rejected = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard rejected is Err(_) else {
      fail("invalid dynamic-thresholds invocation accepted")
    }
  }
}

///|
test "CLI parses read-only SDR thresholds without accepting changes" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "thresholds", "Outlet Temp"])
    is Read(_, SdrThresholds("Outlet Temp")) else {
    fail("expected one explicit sensor")
  }
  for
    args in [
      ["sdr", "thresholds"],
      ["sdr", "thresholds", "sensor", "2"],
      ["sensor", "thresh", "sensor", "unc", "2"],
    ] {
    let rejected = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard rejected is Err(_) else {
      fail("invalid thresholds invocation accepted")
    }
  }
}

///|
test "CLI parses sensor get for one name without other formats" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sensor", "get", "Outlet Temp"])
    is Read(_, SensorGet("Outlet Temp")) else {
    fail("expected one named sensor read")
  }
  for
    args in [
      ["sensor", "get"],
      ["sensor", "get", ""],
      ["sensor", "get", "Temp", "Fan"],
      ["-c", "sensor", "get", "Temp"],
    ] {
    let invoked = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard invoked is Err(_) else { fail("unsupported sensor get was accepted") }
  }
}

///|
test "CLI parses read-only SDR allocation without arguments" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "allocation"]) is Read(_, SdrAllocation) else {
    fail("expected SDR allocation")
  }
  for args in [["sdr", "allocation", "1"], ["sdr", "set-allocation", "1"]] {
    let result = Ok(invocation(prefix + args)) catch { e => Err(e) }
    guard result is Err(_) else {
      fail("invalid allocation invocation accepted")
    }
  }
}

///|
test "CLI parses an SDR clock read but no SDR clock changes" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "time", "get"]) is Read(_, SdrTimeGet) else {
    fail("expected the SDR repository clock read")
  }
  for
    args in [
      ["sdr", "time"],
      ["sdr", "time", "get", "21"],
      ["sdr", "time", "set", "21"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("invalid SDR clock invocation accepted")
    }
  }
}

///|
test "CLI parses Device SDR count scopes without accepting target LUNs" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture", "sdr", "device-info"]
  guard invocation(prefix) is Read(_, SdrDeviceInfo(LocalLunSensors)) else {
    fail("expected LUN 0 sensor count by default")
  }
  guard invocation(prefix + ["sensors"])
    is Read(_, SdrDeviceInfo(LocalLunSensors)) else {
    fail("expected LUN 0 sensor count")
  }
  guard invocation(prefix + ["records"])
    is Read(_, SdrDeviceInfo(DeviceRecords)) else {
    fail("expected device SDR count")
  }
  for args in [["1"], ["sensors", "2"], ["records", "all"]] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported Device SDR options accepted")
    }
  }
}

///|
test "CLI parses a single Device SDR record selector without routing" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture", "sdr", "device-record"]
  guard invocation(prefix + ["first"]) is Read(_, SdrDeviceRecord(0)) else {
    fail("expected explicit first record")
  }
  guard invocation(prefix + ["0x1234"]) is Read(_, SdrDeviceRecord(0x1234)) else {
    fail("expected a concrete record ID")
  }
  for args in [[], ["0"], ["0xffff"], ["65536"], ["first", "2"], ["all"]] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported Device SDR selector accepted")
    }
  }
}

///|
test "CLI parses explicit central SDR header selectors" {
  let prefix = [
    "-E", "-Hfixture.invalid", "-Ufixture", "sdr", "repository-header",
  ]
  guard invocation(prefix + ["first"]) is Read(_, SdrRepositoryHeader(0)) else {
    fail("expected first header")
  }
  guard invocation(prefix + ["last"]) is Read(_, SdrRepositoryHeader(65535)) else {
    fail("expected last header")
  }
  guard invocation(prefix + ["0x0123"]) is Read(_, SdrRepositoryHeader(291)) else {
    fail("expected a concrete header ID")
  }
  for args in [[], ["0"], ["0xffff"], ["all"], ["last", "first"]] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported SDR header selector accepted")
    }
  }
}

///|
test "CLI parses local SDR captures without BMC options" {
  guard invocation(["-c", "sdr", "readraw", "some sdr.bin"])
    is ReadSdrCapture(path, csv=true) else {
    fail("expected a local SDR capture")
  }
  assert_eq(path, "some sdr.bin")
  guard invocation(["sdr", "decode-calibration", "calibration capture.bin"])
    is ReadSdrCalibration(calibration) else {
    fail("expected saved Full Sensor calibration fields")
  }
  assert_eq(calibration, "calibration capture.bin")
  guard invocation(["sdr", "threshold-metadata", "saved threshold SDR.bin"])
    is ReadSdrThresholdMetadata("saved threshold SDR.bin") else {
    fail("expected saved Full Sensor threshold declarations")
  }
  guard invocation(["sdr", "decode-thresholds", "record", "request", "reply"])
    is ReadSavedSensorThresholds("record", "request", "reply") else {
    fail("expected saved threshold logical messages")
  }
  guard invocation(["sdr", "decode-event-status", "record", "request", "reply"])
    is ReadSavedSensorEventStatus("record", "request", "reply") else {
    fail("expected saved event-status logical messages")
  }
  guard invocation(["sdr", "decode-reading", "saved record", "request", "reply"])
    is ReadSavedSensorReading("saved record", "request", "reply") else {
    fail("expected one saved SDR and two logical reading frames")
  }
  guard invocation(["sdr", "decode-reading", "record", "req", "reply", "factor req", "factor reply"])
    is ReadSavedSensorReadingWithFactors("record", "req", "reply", "factor req", "factor reply") else {
    fail("expected a complete optional factor pair")
  }
  guard invocation(["sdr", "reassemble-device-record", "saved pairs.bin"])
    is ReadDeviceSdrFragments("saved pairs.bin") else {
    fail("expected a captured Device SDR fragment stream")
  }
  guard invocation(["sdr", "reassemble-repository-record", "saved central pairs.bin"])
    is ReadRepositorySdrFragments("saved central pairs.bin", raw=false) else {
    fail("expected a captured central SDR repository fragment stream")
  }
  guard invocation(["sdr", "reassemble-repository-record", "saved central pairs.bin", "raw"])
    is ReadRepositorySdrFragments("saved central pairs.bin", raw=true) else {
    fail("expected binary output from a saved central SDR record")
  }
  for
    args in [
      ["sdr", "readraw"],
      ["sdr", "readraw", "x", "y"],
      ["-E", "sdr", "readraw", "x"],
      ["-Hfixture.invalid", "sdr", "readraw", "x"],
      ["-c", "sdr", "decode-calibration", "x"],
      ["-Hfixture.invalid", "sdr", "decode-calibration", "x"],
      ["sdr", "decode-calibration"],
      ["sdr", "decode-calibration", "x", "extra"],
      ["sdr", "threshold-metadata"],
      ["sdr", "threshold-metadata", "x", "extra"],
      ["-c", "sdr", "threshold-metadata", "x"],
      ["sdr", "decode-thresholds", "record", "reply"],
      ["sdr", "decode-thresholds", "record", "request", "reply", "extra"],
      ["-c", "sdr", "decode-thresholds", "record", "request", "reply"],
      ["-E", "sdr", "decode-thresholds", "record", "request", "reply"],
      ["sdr", "decode-event-status", "record", "reply"],
      ["-Hfixture.invalid", "sdr", "decode-event-status", "record", "request", "reply"],
      ["-c", "sdr", "decode-event-status", "record", "request", "reply"],
      ["-Hfixture.invalid", "sdr", "threshold-metadata", "x"],
      ["sdr", "decode-reading", "record", "request"],
      ["sdr", "decode-reading", "record", "request", "reply", "factor-request"],
      ["sdr", "decode-reading", "record", "request", "reply", "factor-request", ""],
      ["sdr", "decode-reading", "record", "", "reply"],
      ["-c", "sdr", "decode-reading", "record", "request", "reply"],
      ["-Hfixture.invalid", "sdr", "decode-reading", "record", "request", "reply"],
      ["-E", "sdr", "reassemble-device-record", "x"],
      ["-c", "sdr", "reassemble-device-record", "x"],
      ["sdr", "reassemble-device-record"],
      ["sdr", "reassemble-device-chain", "--same-device-and-batch"],
      ["-c", "sdr", "reassemble-device-chain", "--same-device-and-batch", "file"],
      ["-E", "sdr", "reassemble-device-chain", "--same-device-and-batch", "file"],
      ["sdr", "reassemble-repository-record"],
      ["-E", "sdr", "reassemble-repository-record", "x"],
      ["-c", "sdr", "reassemble-repository-record", "x"],
    ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("invalid SDR capture arguments were accepted")
    }
  }
}

///|
test "CLI parses local FRU images without BMC options" {
  guard invocation(["fru", "decode", "some image.bin"])
    is ReadFruImage(path, InventoryFields) else {
    fail("expected local FRU inventory fields")
  }
  assert_eq(path, "some image.bin")
  guard invocation(["fru", "reassemble", "saved reads.bin"])
    is ReadSavedFruCapture("saved reads.bin", raw=false) else {
    fail("expected saved FRU read pairs")
  }
  guard invocation(["fru", "reassemble", "saved reads.bin", "raw"])
    is ReadSavedFruCapture("saved reads.bin", raw=true) else {
    fail("expected binary output from a saved FRU inventory")
  }
  guard invocation(["fru", "decode", "image.bin", "rails"])
    is ReadFruImage(_, DcRails) else {
    fail("expected local FRU rail information")
  }
  guard invocation(["fru", "decode", "image.bin", "input"])
    is ReadFruImage(_, PowerInput) else {
    fail("expected local FRU power input information")
  }
  guard invocation(["fru", "decode", "image.bin", "power-signals"])
    is ReadFruImage(_, PowerSignals) else {
    fail("expected local FRU power signal declarations")
  }
  guard invocation(["fru", "decode", "image.bin", "rail-voltage"])
    is ReadFruImage(_, RailVoltage) else {
    fail("expected local FRU rail voltage fields")
  }
  guard invocation(["fru", "decode", "image.bin", "system-guid"])
    is ReadFruImage(_, SystemGuid) else {
    fail("expected stored FRU System Unique ID metadata")
  }
  guard invocation(["fru", "decode", "image.bin", "management-names"])
    is ReadFruImage(_, ManagementNames) else {
    fail("expected stored FRU Management Access names")
  }
  guard invocation(["fru", "decode", "image.bin", "compatibility"])
    is ReadFruImage(_, Compatibility) else {
    fail("expected stored FRU compatibility declarations")
  }
  for
    args in [
      ["fru", "decode"],
      ["fru", "decode", "x", "unknown"],
      ["-c", "fru", "decode", "x"],
      ["-Hfixture.invalid", "fru", "decode", "x"],
      ["-Hfixture.invalid", "fru", "decode", "x", "system-guid"],
      ["-Hfixture.invalid", "fru", "decode", "x", "management-names"],
      ["-Hfixture.invalid", "fru", "decode", "x", "power-signals"],
      ["fru", "reassemble"],
      ["fru", "reassemble", "x", "y"],
      ["-E", "fru", "reassemble", "x"],
      ["-c", "fru", "reassemble", "x"],
      ["-c", "fru", "reassemble", "x", "raw"],
      ["fru", "reassemble", "", "raw"],
    ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("invalid image arguments were accepted")
    }
  }
}

///|
test "saved firmware JSON requires the same-device declaration" {
  let command = ["mc", "compare-firmware"]
  let paths = ["before.rsp", "after.rsp"]
  for flags in [["--same-device", "--json"], ["--json", "--same-device"]] {
    guard invocation(command + flags + paths)
      is CompareSavedFirmware("before.rsp", "after.rsp", as_json=true) else {
      fail("expected a saved firmware JSON comparison")
    }
  }
  guard invocation(command + ["--same-device"] + paths)
    is CompareSavedFirmware("before.rsp", "after.rsp", as_json=false) else {
    fail("expected default text")
  }
  let result = Ok(invocation(command + ["--json"] + paths)) catch { e => Err(e) }
  guard result is Err(_) else { fail("accepted a comparison without a declaration") }
}

///|
test "CLI compares two saved FRU identities without BMC options" {
  let command = ["fru", "compare-identity"]
  guard invocation(command + ["before .bin", "after.bin"])
    is CompareFruIdentity(before, after, as_json=false) else {
    fail("expected two local FRU images")
  }
  assert_eq(before, "before .bin")
  assert_eq(after, "after.bin")
  guard invocation(command + ["--json", "before .bin", "after.bin"])
    is CompareFruIdentity("before .bin", "after.bin", as_json=true) else {
    fail("expected JSON comparison for two saved FRU images")
  }
  for
    args in [
      command,
      command + ["x"],
      command + ["", "y"],
      command + ["x", "y", "z"],
      ["-c"] + command + ["x", "y"],
      ["-Hfixture.invalid"] + command + ["x", "y"],
      ["-E"] + command + ["x", "y"],
      ["-E"] + command + ["--json", "x", "y"],
      command + ["--json", "x", ""],
    ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    guard result is Err(_) else { fail("unexpected FRU comparison arguments") }
  }
}

///|
test "CLI inspects one saved FRU slot without BMC options" {
  let command = ["fru", "inspect-slot", "sdr.bin", "sensor request.bin", "sensor reply.bin", "fru request.bin", "fru reply.bin"]
  guard invocation(command) is InspectSavedFruSlot("sdr.bin", "sensor request.bin", "sensor reply.bin", "fru request.bin", "fru reply.bin", None, as_json=false) else {
    fail("expected one local slot without a supplied FRU image")
  }
  guard invocation(command + ["image with spaces.bin"]) is InspectSavedFruSlot(_, _, _, _, _, Some("image with spaces.bin"), as_json=false) else {
    fail("expected one local slot with the explicit image")
  }
  let format_json = ["fru", "inspect-slot", "--json"] + command[2:].to_owned()
  guard invocation(format_json) is InspectSavedFruSlot(_, _, _, _, _, None, as_json=true) else {
    fail("expected JSON from the same supplied inputs")
  }
  for args in [
    command[:6].to_owned(),
    command + [""],
    command + ["image.bin", "extra"],
    ["-c"] + command,
    ["-Hfixture.invalid"] + command,
    ["-E"] + command,
    format_json[:6].to_owned(),
    ["-Hfixture.invalid"] + format_json,
    ["-c"] + format_json,
  ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    guard result is Err(_) else { fail("unexpected slot inspection arguments") }
  }
}

///|
test "CLI compares two SEL captures without BMC options" {
  let command = ["sel", "compare-captures"]
  guard invocation(command + ["before log.bin", "after.bin"])
    is CompareSelCaptures(before, after, as_json=false) else {
    fail("expected exactly two SEL files")
  }
  assert_eq(before, "before log.bin")
  assert_eq(after, "after.bin")
  guard invocation(command + ["--json", "before log.bin", "after.bin"])
    is CompareSelCaptures("before log.bin", "after.bin", as_json=true) else {
    fail("expected JSON comparison for two saved SEL files")
  }
  for
    args in [
      command,
      command + ["x", ""],
      command + ["x", "y", "z"],
      ["-c"] + command + ["x", "y"],
      ["-Hfixture.invalid"] + command + ["x", "y"],
      ["-E"] + command + ["x", "y"],
      ["-c"] + command + ["--json", "x", "y"],
    ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    guard result is Err(_) else { fail("unexpected SEL comparison arguments") }
  }
}

///|
test "CLI compares two SDR captures without BMC options" {
  let command = ["sdr", "compare-captures"]
  guard invocation(command + ["before inventory.bin", "after.bin"])
    is CompareSdrCaptures(before, after, as_json=false) else {
    fail("expected two local SDR files")
  }
  assert_eq(before, "before inventory.bin")
  assert_eq(after, "after.bin")
  guard invocation(command + ["--json", "before inventory.bin", "after.bin"])
    is CompareSdrCaptures("before inventory.bin", "after.bin", as_json=true) else {
    fail("expected JSON comparison for two saved SDR files")
  }
  for args in [
    command, command + ["x", ""], command + ["x", "y", "z"],
    ["-c"] + command + ["x", "y"], ["-Hfixture.invalid"] + command + ["x", "y"],
    ["-E"] + command + ["x", "y"], ["-Hfixture.invalid"] + command + ["--json", "x", "y"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected SDR comparison arguments") }
  }
}

///|
test "CLI legacy SDR channel record is an offline single-file read" {
  let command = ["sdr", "decode-legacy-channel"]
  guard invocation(command + ["old channel.bin"]) is ReadLegacySdrChannel("old channel.bin") else {
    fail("expected one legacy record file")
  }
  for args in [
    command, command + [""], command + ["x", "y"], ["-c"] + command + ["x"],
    ["-Hfixture.invalid"] + command + ["x"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected legacy-record CLI arguments") }
  }
}

///|
test "CLI parses only supported framing for a saved host Device ID exchange" {
  let command = ["host", "decode-device-id"]
  guard invocation(command + ["bt", "saved request.bin", "saved reply.bin"])
    is ReadHostDeviceId(Bt, "saved request.bin", "saved reply.bin") else {
    fail("expected an explicit offline BT frame pair")
  }
  guard invocation(command + ["ssif", "request", "reply"])
    is ReadHostDeviceId(Ssif, "request", "reply") else {
    fail("expected an explicit offline SSIF block pair")
  }
  for args in [
    command + ["kcs", "one.bin"],
    command + ["unknown", "query", "reply"],
    command + ["smic", "", "reply"],
    ["-E"] + command + ["bt", "query", "reply"],
    ["-c"] + command + ["bt", "query", "reply"],
  ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}

///|
test "CLI compares only two local host declaration files" {
  let command = ["host", "compare-declarations"]
  guard invocation(command + ["saved SPMI", "saved SMBIOS"])
    is CompareSavedHostDeclarations("saved SPMI", "saved SMBIOS") else {
    fail("expected separate ACPI/SMBIOS evidence paths")
  }
  for args in [
    command, command + ["acpi"], command + ["", "smbios"],
    ["-E"] + command + ["acpi", "smbios"], ["-c"] + command + ["acpi", "smbios"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected firmware declaration comparison invocation") }
  }
}

///|
test "CLI decodes only a specified saved SMBIOS IPMI record" {
  let command = ["host", "decode-smbios-ipmi"]
  guard invocation(command + ["stored Type 38.bin"])
    is ReadHostSmbiosIpmi("stored Type 38.bin") else {
    fail("expected an explicitly saved Type 38 record")
  }
  for args in [
    command, command + [""], command + ["x", "extra"],
    ["-E"] + command + ["x"], ["-c"] + command + ["x"],
  ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}

///|
test "CLI decodes saved SPMI tables without a connection" {
  let command = ["host", "decode-spmi"]
  guard invocation(command + ["saved SPMI.bin"])
    is ReadHostSpmi("saved SPMI.bin") else {
    fail("expected an explicitly saved SPMI table")
  }
  for args in [
    command, command + [""], command + ["x", "extra"],
    ["-E"] + command + ["x"], ["-c"] + command + ["x"],
  ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}

///|
test "CLI decodes saved host interface capability files without a connection" {
  let command = ["host", "decode-capabilities"]
  guard invocation(command + ["ssif", "saved response.bin"])
    is ReadHostCapabilities(Ssif, "saved response.bin") else {
    fail("expected local SSIF reply payload")
  }
  for args in [
    command, command + ["kcs"], command + ["bt", ""],
    command + ["lan", "x"], command + ["ssif", "x", "read"],
    ["-c"] + command + ["smic", "x"], ["-E"] + command + ["kcs", "x"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("invalid host capability file invocation accepted") }
  }
}

///|
test "CLI only reads host message flags from a local payload file" {
  let command = ["host", "decode-message-flags"]
  guard invocation(command + ["saved flags.bin"]) is ReadHostMessageFlags("saved flags.bin") else {
    fail("expected one saved host message flags byte")
  }
  for args in [
    command, command + [""], command + ["x", "clear"],
    ["-E"] + command + ["x"], ["-c"] + command + ["x"],
    ["host", "clear-message-flags", "x"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("invalid message flags file invocation accepted") }
  }
}

///|
test "CLI parses only saved KCS SMIC and BT interface status files" {
  let command = ["host", "decode-interface-status"]
  guard invocation(command + ["kcs", "kcs status.bin"])
    is ReadHostInterfaceStatus(Kcs, "kcs status.bin") else {
    fail("expected an offline KCS status byte")
  }
  guard invocation(command + ["smic", "smic flags.bin"])
    is ReadHostInterfaceStatus(Smic, "smic flags.bin") else {
    fail("expected an offline SMIC flags byte")
  }
  guard invocation(command + ["bt", "bt readback.bin"])
    is ReadHostInterfaceStatus(Bt, "bt readback.bin") else {
    fail("expected an offline BT control readback")
  }
  for args in [
    command, command + ["bt"], command + ["ssif", "x"],
    command + ["bt", "x", "extra"], ["-E"] + command + ["bt", "x"],
    ["-c"] + command + ["bt", "x"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected saved interface status invocation") }
  }
}

///|
test "CLI parses saved SSIF repository read blocks without a BMC" {
  let command = ["host", "decode-ssif-sdr"]
  guard invocation(command + ["request block", "response blocks"])
    is ReadSavedSsifSdr("request block", "response blocks") else {
    fail("expected both offline SSIF files")
  }
  for args in [
    command, command + ["request block"], command + ["", "reply"],
    ["-E"] + command + ["request", "reply"], ["-c"] + command + ["request", "reply"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected saved SSIF repository invocation") }
  }
}

///|
test "CLI decodes only a saved whole host self-test exchange" {
  let command = ["host", "decode-selftest"]
  guard invocation(command + ["saved request", "saved result"])
    is ReadSavedSelfTest("saved request", "saved result") else {
    fail("expected the two saved files")
  }
  for args in [
    command, command + ["x"], command + ["req", "reply", "extra"],
    ["-c"] + command + ["req", "reply"], ["-E"] + command + ["req", "reply"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected saved self-test invocation") }
  }
}

///|
test "CLI only decodes a saved host event buffer record" {
  let command = ["host", "decode-event-buffer"]
  guard invocation(command + ["some buffered event.bin"])
    is ReadHostEventBuffer("some buffered event.bin") else {
    fail("expected one saved event record")
  }
  for args in [
    command, command + [""], command + ["x", "clear"],
    ["-E"] + command + ["x"], ["-c"] + command + ["x"],
    ["host", "read-event-buffer"],
  ] {
    let result = Ok(invocation(args)) catch { e => Err(e) }
    guard result is Err(_) else { fail("unexpected host event buffer invocation") }
  }
}

///|
test "CLI parses local SEL captures without BMC options" {
  guard invocation(["-c", "sel", "readraw", "some log.bin"])
    is ReadSelCapture(path, csv=true, json=None) else {
    fail("expected a local SEL capture")
  }
  assert_eq(path, "some log.bin")
  guard invocation(["sel", "readraw", "--json", "some log.bin"])
    is ReadSelCapture("some log.bin", csv=false, json=Some(SelJsonV1)) else {
    fail("expected JSON from a local SEL capture")
  }
  guard invocation(["sel", "readraw", "--json-with-source", "some log.bin"])
    is ReadSelCapture("some log.bin", csv=false, json=Some(SelJsonWithSource)) else {
    fail("expected the JSON source view of a local SEL capture")
  }
  guard invocation(["sel", "decode-entry", "saved request.bin", "saved reply.bin"])
    is ReadSavedSelEntry("saved request.bin", "saved reply.bin", raw=false) else {
    fail("expected one saved SEL logical exchange")
  }
  guard invocation(["sel", "decode-entry", "saved request.bin", "saved reply.bin", "raw"])
    is ReadSavedSelEntry("saved request.bin", "saved reply.bin", raw=true) else {
    fail("expected binary output from a saved whole SEL entry")
  }
  for
    args in [
      ["sel", "readraw"],
      ["sel", "readraw", "a", "b"],
      ["-Hfixture.invalid", "sel", "readraw", "a"],
      ["-E", "sel", "readraw", "a"],
      ["-N1", "sel", "readraw", "a"],
      ["sel", "readraw", "--json"],
      ["sel", "readraw", "--json", ""],
      ["sel", "readraw", "--json", "a", "b"],
      ["-c", "sel", "readraw", "--json", "a"],
      ["-E", "sel", "readraw", "--json", "a"],
      ["sel", "readraw", "--json-with-source"],
      ["sel", "readraw", "--json-with-source", ""],
      ["sel", "readraw", "--json", "--json-with-source", "a"],
      ["-c", "sel", "readraw", "--json-with-source", "a"],
      ["-E", "sel", "readraw", "--json-with-source", "a"],
      ["sdr", "readraw", "--json", "a"],
      ["sdr", "readraw", "--json-with-source", "a"],
      ["sel", "decode-entry", "req"],
      ["sel", "decode-entry", "req", "", "reply"],
      ["-E", "sel", "decode-entry", "req", "reply"],
      ["-c", "sel", "decode-entry", "req", "reply"],
      ["-E", "sel", "decode-entry", "req", "reply", "raw"],
      ["sel", "decode-entry", "req", "reply", "binary"],
    ] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("invalid capture arguments were accepted")
    }
  }
}

///|
test "CLI parses user read channels and rejects account changes" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for
    (args, expected) in [
      (["user", "summary"], 14),
      (["user", "summary", "0"], 0),
      (["user", "summary", "11"], 11),
      (["user", "summary", "14"], 14),
      (["user", "summary", "15"], 15),
    ] {
    guard invocation(prefix + args) is Read(options, UserSummary(channel)) else {
      fail("expected user summary")
    }
    assert_eq(channel, expected)
    assert_eq(options.channel, None)
  }
  for
    (args, expected) in [
      (["user", "list"], 14),
      (["user", "list", "0"], 0),
      (["user", "list", "15"], 15),
    ] {
    guard invocation(prefix + args) is Read(options, UserList(channel)) else {
      fail("expected user list")
    }
    assert_eq(channel, expected)
    assert_eq(options.channel, None)
  }
  guard invocation(prefix + ["-c", "user", "list", "1"])
    is Read(options, UserList(channel)) else {
    fail("expected CSV user list")
  }
  assert_eq(channel, 1)
  assert_eq(options.csv, true)
  for
    (args, expected_channel, expected_id) in [
      (["channel", "getaccess", "1"], 1, None),
      (["channel", "getaccess", "0x0e", "63"], 14, Some(63)),
      (["channel", "getaccess", "15", "1"], 15, Some(1)),
    ] {
    guard invocation(prefix + args)
      is Read(options, ChannelGetAccess(channel, user_id)) else {
      fail("expected channel getaccess")
    }
    assert_eq(channel, expected_channel)
    assert_eq(user_id, expected_id)
    assert_eq(options.channel, None)
  }
  for
    args in [
      ["user"],
      ["user", "summary", "12"],
      ["user", "summary", "13"],
      ["user", "summary", "16"],
      ["user", "summary", "14", "ignored"],
      ["user", "list", "12"],
      ["user", "list", "14", "ignored"],
      ["channel", "getaccess"],
      ["channel", "getaccess", "12"],
      ["channel", "getaccess", "16"],
      ["channel", "getaccess", "1", "0"],
      ["channel", "getaccess", "1", "64"],
      ["channel", "getaccess", "1", "2", "ignored"],
      ["channel", "setaccess", "1", "2"],
      ["user", "test", "1", "password"],
      ["user", "set", "name", "1", "name"],
      ["user", "enable", "1"],
      ["user", "disable", "1"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported user invocation was accepted")
    }
  }
}

///|
test "CLI parses channel info and getciphers while rejecting other channel operations" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for
    (args, expected) in [
      (["channel", "info"], 14),
      (["channel", "info", "0"], 0),
      (["channel", "info", "15"], 15),
    ] {
    guard invocation(prefix + args) is Read(options, ChannelInfo(channel)) else {
      fail("expected channel info")
    }
    assert_eq(channel, expected)
    assert_eq(options.channel, None)
  }
  guard invocation(prefix + ["channel", "getciphers", "ipmi"])
    is Read(options, ChannelGetCiphers(@ipmi.CipherPayload::Ipmi, channel)) else {
    fail("expected IPMI cipher list")
  }
  assert_eq(channel, 14)
  assert_eq(options.channel, None)
  guard invocation(prefix + ["-c", "channel", "getciphers", "sol", "15"])
    is Read(options, ChannelGetCiphers(@ipmi.CipherPayload::Sol, channel)) else {
    fail("expected SOL cipher list")
  }
  assert_eq(channel, 15)
  assert_eq(options.csv, true)
  for
    args in [
      ["channel", "info", "12"],
      ["channel", "info", "14", "ignored"],
      ["channel", "getciphers"],
      ["channel", "getciphers", "foo"],
      ["channel", "getciphers", "ipmi", "12"],
      ["channel", "getciphers", "ipmi", "14", "ignored"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported channel invocation was accepted")
    }
  }
}

///|
test "CLI parses authentication capabilities and rejects invalid privileges" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for
    (channel_text, privilege_text, expected_channel, expected_privilege) in [
      ("0", "1", 0, 1),
      ("1", "2", 1, 2),
      ("11", "3", 11, 3),
      ("14", "4", 14, 4),
      ("15", "5", 15, 5),
      ("14", "15", 14, 15),
    ] {
    guard invocation(
        prefix + ["channel", "authcap", channel_text, privilege_text],
      )
      is Read(options, ChannelAuthCapabilities(channel, privilege)) else {
      fail("expected authentication capabilities")
    }
    assert_eq(channel, expected_channel)
    assert_eq(privilege, expected_privilege)
    assert_eq(options.channel, None)
  }
  for
    args in [
      ["channel", "authcap"],
      ["channel", "authcap", "1"],
      ["channel", "authcap", "12", "2"],
      ["channel", "authcap", "16", "2"],
      ["channel", "authcap", "1", "0"],
      ["channel", "authcap", "1", "6"],
      ["channel", "authcap", "1", "14"],
      ["channel", "authcap", "1", "16"],
      ["channel", "authcap", "1", "2", "ignored"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("invalid authcap invocation was accepted")
    }
  }
}

///|
test "CLI parses DCMI reads and rejects other operations" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["dcmi", "asset_tag"]) is Read(_, DcmiAssetTag) else {
    fail("expected DCMI asset tag read")
  }
  guard invocation(prefix + ["dcmi", "get_mc_id_string"]) is Read(_, DcmiControllerId) else {
    fail("expected DCMI controller identifier read")
  }
  guard invocation(prefix + ["dcmi", "power", "reading"]) is Read(_, DcmiPowerReading) else {
    fail("expected DCMI system power reading")
  }
  guard invocation(prefix + ["dcmi", "power", "get_limit"]) is Read(_, DcmiPowerLimit) else {
    fail("expected DCMI power limit read")
  }
  for args in [["dcmi", "discover"], ["dcmi", "get_temp_reading"]] {
    guard invocation(prefix + args)
      is Read(options, DcmiDiscover | DcmiGetTempReading) else {
      fail("expected DCMI read")
    }
    assert_eq(options.channel, None)
  }
  for
    args in [
      ["dcmi", "discover", "ignored"],
      ["dcmi", "get_temp_reading", "ignored"],
      ["dcmi", "power", "reading", "1_sec"],
      ["dcmi", "power", "get_limit", "ignored"],
      ["dcmi", "power", "set_limit", "100"],
      ["dcmi", "power", "activate"],
      ["dcmi", "power", "deactivate"],
      ["dcmi", "sensors"],
      ["dcmi", "asset_tag", "ignored"],
      ["dcmi", "set_asset_tag", "tag"],
      ["dcmi", "get_mc_id_string", "ignored"],
      ["dcmi", "set_mc_id_string", "id"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported DCMI invocation was accepted")
    }
  }
}

///|
test "CLI parses session selectors and uint32 bounds" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["session", "info", "active"])
    is Read(options, SessionActive) else {
    fail("expected active session info")
  }
  assert_eq(options.channel, None)
  guard invocation(prefix + ["-c", "session", "info", "all"])
    is Read(options, SessionAll) else {
    fail("expected all session info")
  }
  assert_eq(options.channel, None)
  assert_eq(options.csv, true)
  guard invocation(prefix + ["session", "info", "id", "0x12345678"])
    is Read(options, SessionId(id)) else {
    fail("expected session ID")
  }
  assert_eq(id, 0x12345678U)
  assert_eq(options.channel, None)
  guard invocation(prefix + ["-c", "session", "info", "handle", "256"])
    is Read(options, SessionHandle(handle)) else {
    fail("expected session handle")
  }
  assert_eq(handle, 256U)
  assert_eq(options.csv, true)
  guard invocation(prefix + ["session", "info", "handle", "0xffffffff"])
    is Read(_, SessionHandle(handle)) else {
    fail("expected maximum session handle input")
  }
  assert_eq(handle, 0xffffffffU)
  for
    args in [
      ["session", "info"],
      ["session", "info", "id"],
      ["session", "info", "handle"],
      ["session", "info", "active", "ignored"],
      ["session", "info", "all", "ignored"],
      ["session", "info", "id", "1", "ignored"],
      ["session", "info", "handle", "1", "ignored"],
      ["session", "info", "slot", "1"],
      ["session", "info", "handle", "-1"],
      ["session", "info", "handle", "0x100000000"],
      ["session", "info", "id", "0x1_2"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported session invocation was accepted")
    }
  }
}

///|
test "CLI parses identify requests and preserves interval text" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for
    (args, expected) in [
      (["chassis", "identify"], ""),
      (["chassis", "identify", "0"], "0"),
      (["chassis", "identify", "255"], "255"),
      (["chassis", "identify", "force"], "force"),
      (["chassis", "identify", "010"], "010"),
      (["chassis", "identify", "help"], "help"),
      (["chassis", "identify", "invalid", "ignored"], "invalid"),
    ] {
    guard invocation(prefix + args) is Read(options, Identify(argument)) else {
      fail("expected identify request")
    }
    assert_eq(options.channel, None)
    assert_eq(argument, expected)
  }
}

///|
test "CLI rejects an explicitly empty chassis identify argument" {
  let command = ["chassis", "identify", ""]
  let prefix = ["-E", "-Hfixture.invalid", "-Utester"]
  for args in [prefix + command, command, prefix + command + ["ignored"]] {
    try invocation(args) catch {
      CliError(message) =>
        assert_eq(message, "chassis identify argument must not be empty")
      error => raise error
    } noraise {
      _ => fail("accepted an empty identify argument")
    }
  }
}

///|
test "CLI parses POH and ignores reference trailing arguments" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["chassis", "poh", "ignored"])
    is Read(options, PowerOnHours) else {
    fail("expected POH read")
  }
  assert_eq(options.channel, None)
  let result = Ok(invocation(prefix + ["chassis", "POH"])) catch {
    error => Err(error)
  }
  guard result is Err(_) else { fail("case-sensitive POH alias was accepted") }
}

///|
test "CLI policy list ignores reference trailing words and rejects policy changes" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["chassis", "policy", "list", "always-on", "15"])
    is Read(options, PowerPolicies) else {
    fail("expected policy support query")
  }
  assert_eq(options.channel, None)
  for args in [["chassis", "policy"], ["chassis", "policy", "LIST"]] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported policy invocation accepted")
    }
  }
  for policy in ["always-on", "always-off", "previous"] {
    let result = Ok(invocation(prefix + ["chassis", "policy", policy])) catch {
      error => Err(error)
    }
    guard result is Err(_) else { fail("policy change was accepted") }
  }
}

///|
test "CLI restart cause is a read and ignores reference trailing arguments" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["chassis", "restart_cause", "power", "reset"])
    is Read(options, RestartCause) else {
    fail("expected stored restart cause read")
  }
  assert_eq(options.channel, None)
  for
    args in [
      ["chassis", "RESTART_CAUSE"],
      ["mc", "restart_cause"],
      ["restart_cause"],
      ["chassis", "restart"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported restart invocation accepted")
    }
  }
}

///|
test "CLI boot parameter 5 preserves reference selectors and ignores later arguments" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  for
    (args, expected) in [
      (["5"], 0),
      (["0x85", "0xff", "255", "power", "reset"], 255),
      (["0205", "0377"], 255),
      ([" \t+0x85", " \t+0XFF"], 255),
    ] {
    guard invocation(prefix + ["chassis", "bootparam", "get"] + args)
      is Read(options, BootParameter(parameter, selector)) else {
      fail("expected parameter 5 read")
    }
    assert_eq(options.channel, None)
    assert_eq(parameter.to_int(), 5)
    assert_eq(selector.to_int(), expected)
  }
  for
    args in [
      ["chassis", "bootparam", "get"],
      ["chassis", "bootparam", "get", "8"],
      ["chassis", "bootparam", "get", "9"],
      ["chassis", "bootparam", "get", "261"],
      ["chassis", "bootparam", "get", "5", "256"],
      ["chassis", "bootparam", "get", "0x8_5"],
      ["chassis", "bootparam", "get", "5", "0x0xff"],
      ["chassis", "bootparam", "GET", "5"],
      ["chassis", "bootparam", "set", "bootflag", "pxe"],
      ["chassis", "bootdev", "pxe"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else { fail("unsupported boot invocation accepted") }
  }
}

///|
test "CLI reads supported boot parameters and masks only the parameter high bit" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester", "chassis", "bootparam", "get"]
  for expected in 0..<8 {
    for supplied in [expected, expected + 128] {
      guard invocation(prefix + [supplied.to_string(), "255", "255", "set"])
        is Read(options, BootParameter(parameter, selector)) else {
        fail("expected boot state parameter read")
      }
      assert_eq(options.channel, None)
      assert_eq(parameter.to_int(), expected)
      assert_eq(selector.to_int(), 255)
    }
  }
}

///|
test "CLI mailbox alias keeps reference nonnegative short block casting" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester", "chassis", "bootmbox"]
  for (text, expected) in [("0", 0), ("0xff", 255), ("0400", 0), ("32767", 255)] {
    guard invocation(prefix + ["get", "block", text, "set", "bootflag", "pxe"])
      is Read(_, BootParameter(parameter, selector)) else {
      fail("expected one explicit mailbox block")
    }
    assert_eq(parameter.to_int(), 7)
    assert_eq(selector.to_int(), expected)
  }
  for
    tail in [
      ["get"],
      ["get", "text", "block", "0"],
      ["get", "block"],
      ["get", "block", "-1"],
      ["get", "block", "32768"],
      ["set", "block", "0"],
    ] {
    let result = Ok(invocation(prefix + tail)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("mailbox enumeration/text/write accepted")
    }
  }
}

///|
test "CLI parses LAN print and printconf with explicit or automatic channels" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["lan", "print"]) is Read(auto, LanPrint) else {
    fail("expected automatic LAN print")
  }
  assert_eq(auto.channel, None)
  guard invocation(prefix + ["lan", "printconf", "014"])
    is Read(explicit, LanPrint) else {
    fail("expected explicit LAN printconf")
  }
  assert_eq(explicit.channel, Some(12))
  for
    args in [
      ["lan", "Print"],
      ["lan", "print", "0"],
      ["lan", "print", "15"],
      ["lan", "print", "1", "extra"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("invalid LAN print invocation was accepted")
    }
  }
}

///|
test "CLI parses only explicit LAN6 router channels and does not allow mutations" {
  let prefix = ["-E", "-Hfixture.invalid", "-Utester"]
  guard invocation(prefix + ["lan6", "router-policy", "0x0e"])
    is Read(_, Lan6RouterPolicy(14)) else {
    fail("expected one explicit channel policy read")
  }
  guard invocation(prefix + ["lan6", "router-slots", "1"])
    is Read(_, Lan6RouterSlots(1)) else {
    fail("expected one explicit channel slot read")
  }
  guard invocation(prefix + ["lan6", "router-prefix-status", "1", "0xfe"])
    is Read(_, Lan6RouterPrefixStatus(1, 254)) else {
    fail("expected one explicit indexed prefix status")
  }
  guard invocation(prefix + ["lan6", "router-hop-limit", "14"])
    is Read(_, Lan6RouterHopLimit(14)) else {
    fail("expected one global hop-limit read on the explicit channel")
  }
  for args in [
    ["lan6", "router-policy", "0"],
    ["lan6", "router-policy", "15"],
    ["lan6", "router-policy", "1", "extra"],
    ["lan6", "router-slots"],
    ["lan6", "router-slots", "auto"],
    ["lan6", "router-prefix-status", "14"],
    ["lan6", "router-prefix-status", "14", "255"],
    ["lan6", "router-hop-limit", "1", "2"],
    ["-c", "lan6", "router-slots", "1"],
    ["lan6", "set", "1", "router-policy", "both"],
  ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}

///|
test "CLI parses only explicit LAN6 print selectors" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["lan6", "PRINT", "0x0e", "SUPPORT"])
    is Read(options, Lan6Print(Support, 14)) else {
    fail("expected explicit LAN6 support")
  }
  assert_eq(options.channel, None)
  guard invocation(prefix + ["lan6", "print", "014", "enables"])
    is Read(_, Lan6Print(AddressingEnables, 12)) else {
    fail("expected explicit LAN6 addressing enables")
  }
  guard invocation(prefix + ["lan6", "print", "014", "TRAFFIC_CLASS"])
    is Read(_, Lan6Print(TrafficClass, 12)) else {
    fail("expected explicit LAN6 traffic class")
  }
  guard invocation(prefix + ["lan6", "print", "14", "static_hops"])
    is Read(_, Lan6Print(StaticHops, 14)) else {
    fail("expected explicit LAN6 static hop limit")
  }
  guard invocation(prefix + ["lan6", "print", "0x0e", "FLOW_LABEL"])
    is Read(_, Lan6Print(FlowLabel, 14)) else {
    fail("expected explicit LAN6 flow label")
  }
  guard invocation(prefix + ["lan6", "print", "1", "STATUS"])
    is Read(_, Lan6Print(AddressStatus, 1)) else {
    fail("expected explicit LAN6 address status")
  }
  guard invocation(prefix + ["lan6", "print", "14", "STATIC_ADDR", "0xff"])
    is Read(_, Lan6Print(StaticAddress(255), 14)) else {
    fail("expected one indexed LAN6 static address")
  }
  guard invocation(prefix + ["lan6", "print", "1", "DYNAMIC_ADDR", "0xff"])
    is Read(_, Lan6Print(DynamicAddress(255), 1)) else {
    fail("expected one indexed LAN6 dynamic address")
  }
  for
    args in [
      ["lan6", "print"],
      ["lan6", "print", "14"],
      ["lan6", "print", "0", "support"],
      ["lan6", "print", "15", "support"],
      ["lan6", "print", "invalid", "support"],
      ["lan6", "print", "enables"],
      ["lan6", "print", "14", "static_duid_stg"],
      ["lan6", "print", "14", "flow_label", "0"],
      ["lan6", "print", "14", "traffic_class", "0"],
      ["lan6", "print", "14", "static_hops", "1"],
      ["lan6", "print", "14", "enables", "0"],
      ["lan6", "print", "14", "status", "0"],
      ["lan6", "print", "14", "static_addr"],
      ["lan6", "print", "14", "static_addr", "-1"],
      ["lan6", "print", "14", "static_addr", "256"],
      ["lan6", "print", "14", "static_addr", "1", "0"],
      ["lan6", "print", "14", "dynamic_addr"],
      ["lan6", "print", "14", "dynamic_addr", "256"],
      ["lan6", "print", "14", "dynamic_addr", "1", "0"],
      ["lan6", "set", "14", "enables", "both"],
    ] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("unsupported LAN6 invocation was accepted")
    }
  }
}

///|
test "CLI parses alert enumeration and explicit destinations" {
  let prefix = ["-E", "-H127.0.0.1", "-Utester"]
  guard invocation(prefix + ["lan", "alert", "print"])
    is Read(auto, Alerts(None)) else {
    fail("expected automatic alert enumeration")
  }
  assert_eq(auto.channel, None)
  guard invocation(prefix + ["lan", "alert", "PrInT", "016", "+0x0"])
    is Read(single, Alerts(Some(destination))) else {
    fail("expected one alert destination")
  }
  assert_eq(single.channel, Some(14))
  assert_eq(destination, 0)
  guard invocation(prefix + ["lan", "alert", "print", "1"])
    is Read(all, Alerts(None)) else {
    fail("expected explicit alert enumeration")
  }
  assert_eq(all.channel, Some(1))
}

///|
test "CLI numbers use reference digits rather than MoonBit literal syntax" {
  for args in [["-C1_7", "-V"], ["-p0x0x26f", "-V"]] {
    let result = Ok(invocation(args)) catch { error => Err(error) }
    guard result is Err(_) else {
      fail("reference-invalid number was accepted")
    }
  }
  for text in ["17", "0x11", "021", " \t+0X11"] {
    assert_eq(number(text, 0, 255), 17)
  }
  assert_eq(number("-0", 0, 255), 0)
}
