///|
test "LAN6 router declarations preserve revisions, flags and raw counts" {
  for bits in 0..<256 {
    let raw = bits.to_byte()
    let response = Response::{ completion_code: 0, data: Bytes::from_array([0x21, raw]), }
    let policy = response.lan6_router_policy()
    assert_eq(policy.revision, 0x21)
    assert_eq(policy.flags_raw, raw)
    assert_eq(policy.static_enabled(), (bits & 1) == 1)
    assert_eq(policy.dynamic_enabled(), (bits & 2) == 2)
    let slots = response.lan6_router_slots()
    assert_eq(slots.revision, 0x21)
    assert_eq(slots.capacity_raw, raw)
  }
}

///|
test "LAN6 router declarations reject incomplete and unsuccessful replies" {
  for data in [b"", b"\x11", b"\x11\x00\x00"] {
    let response = Response::{ completion_code: 0, data, }
    try response.lan6_router_policy() catch {
      ProtocolError(message) =>
        assert_eq(message, "IPv6 router address policy requires a revision and one data byte")
    } noraise {
      _ => fail("unexpected router policy response length accepted")
    }
    try response.lan6_router_slots() catch {
      ProtocolError(message) =>
        assert_eq(message, "IPv6 router info capacity requires a revision and one data byte")
    } noraise {
      _ => fail("unexpected router info capacity response length accepted")
    }
  }
  let unsupported = Response::{ completion_code: 0x80, data: b"\x11\x00", }
  try unsupported.lan6_router_slots() catch {
    ProtocolError(message) =>
      assert_eq(message, "Get IPv6 router info capacity failed (completion code 128)")
  } noraise {
    _ => fail("unsupported parameter was mistaken for a reported zero")
  }
}
