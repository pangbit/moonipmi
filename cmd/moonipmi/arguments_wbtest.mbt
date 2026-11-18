///|
test "CLI parses explicit and automatic LAN statistics invocation" {
  guard invocation([
      "-cE", "-H127.0.0.1", "-p", "0x26f", "-Utester", "-Ilanplus", "-C0x11", "-LUSER+",
      "-N1", "-R1", "--", "lan", "stats", "get", "016",
    ])
    is Statistics(options) else {
    fail("expected statistics")
  }
  assert_eq(options.host, "127.0.0.1")
  assert_eq(options.port, 623)
  assert_eq(options.username, "tester")
  assert_eq(options.exchange_timeout_ms, 1000)
  assert_eq(options.channel, Some(14))
  guard invocation(["-E", "-H", "::1", "-U", "tester", "lan", "stats", "get"])
    is Statistics(auto) else {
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
