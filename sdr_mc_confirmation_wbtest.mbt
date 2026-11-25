///|
fn synthetic_mc_confirmation(body : Bytes) -> SdrMcConfirmation? raise ProtocolError {
  let header = Bytes::from_array([1, 0, 0x51, 0x13, body.length().to_byte()])
  decode_sdr_record(header + body).mc_confirmation()
}

///|
test "controller confirmation records keep firmware fields and raw GUID" {
  let prefix = b"\x23\x17\x34\x9f\x09\x02\x34\x12\xa5\x9a\x78"
  let guid = b"\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f"
  guard synthetic_mc_confirmation(prefix + guid) is Some(recorded) else {
    fail("expected stored management controller identity")
  }
  assert_eq((recorded.address_byte, recorded.channel), (0x23, 3))
  assert_eq((recorded.device_id, recorded.device_revision), (Some(0x17), 4))
  assert_eq((recorded.firmware_major, recorded.firmware_minor_bcd), (31, 0x09))
  assert_eq(recorded.ipmi_version_bcd, 0x02)
  assert_eq(recorded.manufacturer_id, Some(0x51234))
  assert_eq(recorded.product_id, ProductId(0x789a))
  assert_eq(recorded.raw_guid, Some(guid))
}

///|
test "controller confirmation keeps unspecified and ignore sentinels distinct" {
  let no_guid = Bytes::from_array(Array::make(16, 0))
  let first = b"\x20\x00\x00\x80\xfa\x00\xff\xff\xff"
  guard synthetic_mc_confirmation(first + b"\xff\xff" + no_guid) is Some(ignored) else {
    fail("expected ignore-for-comparison sentinels")
  }
  assert_eq(ignored.device_id, None)
  assert_eq(ignored.manufacturer_id, None)
  assert_eq(ignored.product_id, IgnoreForComparison)
  assert_eq(ignored.raw_guid, None)
  assert_eq((ignored.firmware_minor_bcd, ignored.ipmi_version_bcd), (0xfa, 0))
  guard synthetic_mc_confirmation(first + b"\x00\x00" + no_guid) is Some(unspecified) else {
    fail("expected unspecified Product ID")
  }
  assert_eq(unspecified.product_id, Unspecified)
}

///|
test "controller confirmation lengths must include every stored GUID byte" {
  for length in [11, 26, 28] {
    let wrong = Bytes::from_array(Array::make(length, 0))
    let result = Ok(synthetic_mc_confirmation(wrong)) catch { e => Err(e) }
    guard result is Err(_) else { fail("accepted wrong confirmation length") }
  }
  assert_eq(decode_sdr_record(b"\x01\x00\x51\x12\x00").mc_confirmation(), None)
}
