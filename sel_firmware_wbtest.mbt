///|
fn firmware_test_event(
  type_ : Byte,
  revision : Byte,
  event_type : Byte,
  data1 : Byte,
  code : Byte,
) -> SelEvent raise {
  let head = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00"
  let data = Bytes::from_array([revision, type_, 0x31, event_type, data1, code, 0xab])
  guard decode_sel_record(head + data).event() is Some(event) else {
    fail("expected synthetic firmware event")
  }
  event
}

///|
test "firmware event extensions preserve code ranges, unspecified and reserved values" {
  for code in 0..=255 {
    let value = code.to_byte()
    let error = firmware_test_event(0x0f, 4, 0x6f, 0xc0, value)
    let hang = firmware_test_event(0x0f, 4, 0xef, 0xc1, value)
    let progress = firmware_test_event(0x0f, 4, 0x6f, 0xc2, value)
    let error_defined = code >= 1 && code <= 0x0d
    let stage_defined = code >= 1 && code <= 0x19 && code != 0x15
    assert_eq(error.firmware_detail() is Some(_), error_defined)
    assert_eq(hang.firmware_detail() is Some(_), stage_defined)
    assert_eq(progress.firmware_detail(), hang.firmware_detail())
    assert_eq(progress.event_data, Bytes::from_array([0xc2, value, 0xab]))
  }
  assert_eq(firmware_test_event(0x0f, 4, 0x6f, 0xc0, 2).firmware_detail(),
    Some("Firmware found no usable system memory"))
  assert_eq(firmware_test_event(0x0f, 4, 0x6f, 0xc2, 2).firmware_detail(),
    Some("Initializing disks"))
}

///|
test "firmware event extensions do not decode OEM, untagged or unrelated bytes" {
  for tag in [0x02, 0x42, 0x82, 0xc3] {
    assert_eq(firmware_test_event(0x0f, 4, 0x6f, tag.to_byte(), 2).firmware_detail(), None)
  }
  assert_eq(firmware_test_event(0x0f, 3, 0x6f, 0xc2, 2).firmware_detail(), None)
  assert_eq(firmware_test_event(0x0c, 4, 0x6f, 0xc2, 2).firmware_detail(), None)
  assert_eq(firmware_test_event(0x0f, 4, 0x08, 0xc2, 2).firmware_detail(), None)
  let all_ = ["Firmware/POST error", "Firmware hang", "Firmware progress"]
  let compact = presence_sensor(0x0f, 0x6f)
  for offset in 0..<16 {
    let event = firmware_test_event(0x0f, 4, 0x6f, (0xc0 | offset).to_byte(), 2)
    assert_eq(event.discrete_description(), all_.get(offset))
    assert_eq(compact.discrete_state_name(offset), all_.get(offset))
  }
}
