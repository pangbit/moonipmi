///|
fn memory_test_event(revision : Byte, event_type : Byte, offset : Int32) -> SelEvent raise {
  let raw = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00" +
    Bytes::from_array([revision, 0x0c, 0x31, event_type, (0xc0 | offset).to_byte(), 0x12, 0x34])
  guard decode_sel_record(raw).event() is Some(event) else {
    fail("expected synthetic memory event")
  }
  event
}

///|
test "standard memory states align between recorded SEL events and SDR bit labels" {
  let sensor = presence_sensor(0x0c, 0x6f)
  let labels = [
    "Correctable memory error (ECC or other)",
    "Uncorrectable memory error (ECC or other)",
    "Memory parity error",
    "Memory scrub failed (stuck bit)",
    "Memory device disabled",
    "Correctable memory error logging limit reached",
    "Memory presence detected",
    "Memory configuration error",
    "Spare memory",
    "Memory automatically throttled",
    "Memory critical overtemperature",
  ]
  for offset in 0..<16 {
    let expected = labels.get(offset)
    let event = memory_test_event(4, 0xef, offset)
    assert_true(event.deassertion)
    assert_eq(event.event_data, Bytes::from_array([(0xc0 | offset).to_byte(), 0x12, 0x34]))
    assert_eq(event.discrete_description(), expected)
    assert_eq(sensor.discrete_state_name(offset), expected)
  }
}

///|
test "standard memory states do not reinterpret other revisions or event layouts" {
  assert_eq(memory_test_event(3, 0x6f, 0).discrete_description(), None)
  assert_eq(memory_test_event(4, 1, 0).discrete_description(), None)
  assert_eq(presence_sensor(0x0c, 9).discrete_state_name(0), Some("Device Disabled"))
}

///|
test "recorded memory spare module code requires its own standard tag and base offset" {
  let base = memory_test_event(4, 0xef, 8)
  for selector in 0..<256 {
    let first = selector.to_byte()
    let event = { ..base, event_data: Bytes::from_array([first, 0xa5, 0xff]) }
    assert_eq(event.reported_memory_spare_module(), if (selector & 0x3f) == 0x38 { Some(0xff) } else { None })
    assert_eq(event.event_data, Bytes::from_array([first, 0xa5, 0xff]))
  }
  let good = { ..base, event_data: b"\x38\xff\x00" }
  assert_eq(good.reported_memory_spare_module(), Some(0))
  assert_eq(SelEvent::{ ..good, revision: 3 }.reported_memory_spare_module(), None)
  assert_eq(SelEvent::{ ..good, sensor_type: 8 }.reported_memory_spare_module(), None)
  assert_eq(SelEvent::{ ..good, event_type: 8 }.reported_memory_spare_module(), None)
  assert_eq(SelEvent::{ ..good, event_data: b"\x38\xff" }.reported_memory_spare_module(), None)
}
