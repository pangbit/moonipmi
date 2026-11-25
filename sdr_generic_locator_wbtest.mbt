///|
fn synthetic_generic_locator(body : Bytes) -> SdrGenericLocator? raise ProtocolError {
  let header = Bytes::from_array([1, 0, 0x51, 0x10, body.length().to_byte()])
  decode_sdr_record(header + body).generic_locator()
}

///|
test "generic device locator separates address and split channel bits" {
  guard synthetic_generic_locator(
      b"\x24\xa3\xb9\x83\x77\x09\x02\x08\x83\x55\xc4CTRL",
    ) is Some(loc) else {
    fail("expected saved generic device locator")
  }
  assert_eq(loc.access_address_byte, 0x24)
  assert_eq(loc.device_address_byte, 0xa3)
  assert_eq(loc.slave_address_7bit(), 0x51)
  assert_eq(loc.channel_lun_bus_byte, 0xb9)
  assert_eq((loc.channel(), loc.access_lun(), loc.private_bus_field()), (13, 3, 1))
  assert_eq(loc.span_byte, 0x83)
  assert_eq(loc.additional_addresses(), 3)
  assert_eq((loc.device_type, loc.device_modifier), (9, 2))
  assert_eq((loc.entity_id, loc.entity_instance, loc.oem), (Some(8), 0x83, 0x55))
  assert_eq(loc.id_type_length, 0xc4)
  assert_eq((loc.raw_name, loc.name), (b"CTRL", Some("CTRL")))
}

///|
test "generic device locator reports no extra addresses for a single device" {
  guard synthetic_generic_locator(
      b"\x00\xa2\x00\x00\x00\x0a\x00\x00\x00\x00\xc2\x80\xff",
    ) is Some(loc) else {
    fail("expected saved single-address locator")
  }
  assert_eq((loc.channel(), loc.additional_addresses()), (0, 0))
  assert_eq(loc.slave_address_7bit(), 0x51)
  assert_eq(loc.entity_id, None)
  assert_eq((loc.raw_name, loc.name), (b"\x80\xff", None))
}

///|
test "generic device locator guards stored length without interpreting other SDR types" {
  let first = b"\x24\xa3\xb9\x83\x00\x09\x02\x08\x03\x00"
  for body in [first, first + b"\xc1X", first + b"\xc4CTRLX"] {
    let result = Ok(synthetic_generic_locator(body)) catch { e => Err(e) }
    guard result is Err(_) else { fail("accepted malformed generic metadata") }
  }
  assert_eq(decode_sdr_record(b"\x01\x00\x51\x11\x00").generic_locator(), None)
}
