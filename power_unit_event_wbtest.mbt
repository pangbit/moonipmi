///|
fn power_unit_test_event(sensor_type : Byte, offset : Int32) -> SelEvent raise {
  let raw = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04" +
    Bytes::from_array([sensor_type, 0x31, 0x6f, (0xc0 | offset).to_byte(), 0x12, 0x34])
  guard decode_sel_record(raw).event() is Some(event) else {
    fail("expected synthetic power sensor event")
  }
  event
}

///|
test "power unit states share all standard offsets between recorded SEL and SDR" {
  let sensor = presence_sensor(0x09, 0x6f)
  let labels = [
    "Power unit powered off or down",
    "Power unit cycled",
    "Power unit 240 VA power-down",
    "Power unit interlock power-down",
    "Power unit input lost",
    "Power unit soft-power control failure",
    "Power unit failure detected",
    "Power unit failure predicted",
  ]
  for offset in 0..<16 {
    let expected = labels.get(offset)
    let event = power_unit_test_event(0x09, offset)
    assert_eq(event.event_data, Bytes::from_array([(0xc0 | offset).to_byte(), 0x12, 0x34]))
    assert_eq(event.discrete_description(), expected)
    assert_eq(sensor.discrete_state_name(offset), expected)
  }
}

///|
test "power unit states do not imply individual PSU presence or failure" {
  assert_eq(power_unit_test_event(0x09, 0).discrete_description(), Some("Power unit powered off or down"))
  assert_eq(power_unit_test_event(0x08, 0).discrete_description(), Some("PSU presence detected"))
  assert_eq(power_unit_test_event(0x09, 6).discrete_description(), Some("Power unit failure detected"))
  assert_eq(power_unit_test_event(0x08, 6).discrete_description(), Some("PSU configuration error"))
}
