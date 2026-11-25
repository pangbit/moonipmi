///|
fn chipset_report(tag : Byte, wanted : Byte, at_request : Byte) -> SelEvent raise {
  let header = b"\x10\x00\x02\x01\x00\x00\x00\x20\x00\x04\x19\x31\x6f"
  let payload = Bytes::from_array([tag, wanted, at_request])
  guard decode_sel_record(header + payload).event() is Some(event) else {
    fail("expected synthetic chipset event")
  }
  event
}

///|
test "chipset power failure distinguishes reserved request and explicit unknown state" {
  for raw in 0..<256 {
    let byte_ = raw.to_byte()
    let event = chipset_report(0xf0, byte_, byte_)
    guard event.chipset_power_failure() is Some(context) else {
      fail("expected two standard-tagged power codes")
    }
    assert_eq(context.requested_raw, Some(byte_))
    assert_eq(context.at_request_raw, Some(byte_))
    assert_eq(context.requested_label() is Some(_), raw <= 0x0c)
    assert_eq(context.at_request_label() is Some(_), raw <= 0x0d)
    assert_eq(event.event_data, Bytes::from_array([0xf0, byte_, byte_]))
  }
  guard chipset_report(0xf0, 0x0d, 0x0d).chipset_power_failure() is Some(context) else {
    fail("expected context even for unknown and reserved raw bytes")
  }
  assert_eq(context.requested_label(), None)
  assert_eq(context.at_request_label(), Some("state at request reported as unknown"))
}

///|
test "chipset power failure requires each field's independent tag" {
  for tag in 0..<256 {
    let event = chipset_report(tag.to_byte(), 5, 0)
    let expected_request = (tag & 0xcf) == 0xc0
    let expected_at_request = (tag & 0x3f) == 0x30
    let out = event.chipset_power_failure()
    assert_eq(out is Some(_), expected_request || expected_at_request)
    if out is Some(context) {
      assert_eq(context.requested_raw, if expected_request { Some(5) } else { None })
      assert_eq(context.at_request_raw, if expected_at_request { Some(0) } else { None })
    }
  }
  assert_eq(system_report(0x19, 3, 0x6f, 0xf0, 0).chipset_power_failure(), None)
  assert_eq(system_report(0x09, 4, 0x6f, 0xf0, 0).chipset_power_failure(), None)
  assert_eq(system_report(0x19, 4, 0x08, 0xf0, 0).chipset_power_failure(), None)
}
