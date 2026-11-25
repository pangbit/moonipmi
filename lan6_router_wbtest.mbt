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
test "LAN6 router declarations keep prefix sentinels separate from global hop limits" {
  for n in 0..<256 {
    let raw = n.to_byte()
    let prefix = Response::{
      completion_code: 0,
      data: Bytes::from_array([0xe1, 0xfe, raw]),
    }.lan6_router_prefix_status(0xfe)
    assert_eq(prefix.revision, 0xe1)
    assert_eq(prefix.index, 0xfe)
    assert_eq(prefix.length_raw, raw)
    assert_eq(prefix.prefix_length(), if n <= 128 { Some(n) } else { None })
    assert_eq(prefix.unspecified(), n == 255)
    let hop = Response::{
      completion_code: 0,
      data: Bytes::from_array([0x51, raw]),
    }.lan6_router_hop_limit()
    assert_eq(hop.revision, 0x51)
    assert_eq(hop.hop_limit_raw, raw)
    assert_eq(hop.advertised_limit(), if n == 0 { None } else { Some(n) })
  }
}

///|
test "LAN6 router declarations reject a wrong prefix selector and reserved set index" {
  let other = Response::{ completion_code: 0, data: b"\x11\x02\x20", }
  try other.lan6_router_prefix_status(1) catch {
    ProtocolError(message) => assert_eq(message, "IPv6 router prefix selector does not match")
  } noraise {
    _ => fail("an unrelated set was mistaken for the requested set")
  }
  try other.lan6_router_prefix_status(0xff) catch {
    ProtocolError(message) => assert_eq(message, "IPv6 router set index must be in 0..254")
  } noraise {
    _ => fail("reserved set index was accepted")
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
