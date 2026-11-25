///|
fn synthetic_mc_locator(body : Bytes) -> SdrMcLocator? raise ProtocolError {
  let header = Bytes::from_array([1, 0, 0x51, 0x12, body.length().to_byte()])
  decode_sdr_record(header + body).mc_locator()
}

///|
test "management controller locator retains raw route and declared capability bits" {
  guard synthetic_mc_locator(
      b"\x23\xa3\xe5\x9f\x10\x11\x12\x07\x82\x55\xc4BMC2",
    ) is Some(loc) else {
    fail("expected recorded management controller locator")
  }
  assert_eq((loc.address_byte, loc.channel_byte), (0x23, 0xa3))
  assert_eq(loc.power_and_initialization_flags, 0xe5)
  assert_eq(loc.declared_capabilities, 0x9f)
  assert_eq(loc.entity_id, Some(7))
  assert_eq(loc.entity_instance, 0x82)
  assert_eq(loc.oem, 0x55)
  assert_eq(loc.id_type_length, 0xc4)
  assert_eq(loc.raw_name, b"BMC2")
  assert_eq(loc.name, Some("BMC2"))
  assert_eq(loc.capability_names(), [
    "sensor device", "SDR access", "SEL device", "FRU inventory",
    "IPMB event receiver", "chassis device",
  ])
}

///|
test "management controller locator distinguishes no declared capabilities and unsupported names" {
  guard synthetic_mc_locator(
      b"\x20\x00\x00\x00\x00\x00\x00\x00\x00\x00\xc2\x80\xff",
    ) is Some(loc) else {
    fail("expected stored locator without decodable name")
  }
  assert_eq(loc.entity_id, None)
  assert_eq(loc.name, None)
  assert_eq(loc.raw_name, b"\x80\xff")
  assert_true(loc.capability_names().is_empty())
}

///|
test "management controller locator rejects malformed structure not unrelated SDRs" {
  let first = b"\x20\x00\x00\x02\x00\x00\x00\x00\x00\x00"
  for body in [first, first + b"\xc1A", first + b"\xc4BMC"] {
    let result = Ok(synthetic_mc_locator(body)) catch { e => Err(e) }
    guard result is Err(_) else { fail("accepted malformed controller locator") }
  }
  assert_eq(decode_sdr_record(b"\x01\x00\x51\x11\x00").mc_locator(), None)
}
