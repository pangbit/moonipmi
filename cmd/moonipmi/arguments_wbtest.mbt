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
