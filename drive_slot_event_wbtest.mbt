///|
fn drive_slot_test_event(offset : Int32) -> SelEvent raise {
  let prefix = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04\x0d\x31\xef"
  let body = Bytes::from_array([(0xc0 | offset).to_byte(), 0x12, 0x34])
  guard decode_sel_record(prefix + body).event() is Some(event) else {
    fail("expected synthetic Drive Slot event")
  }
  event
}

///|
test "drive bay states share existing Compact labels without adding reserved offsets" {
  let sensor = presence_sensor(0x0d, 0x6f)
  let known = [
    "Drive Present", "Drive Fault", "Predictive Failure", "Hot Spare", "Parity Check In Progress",
    "In Critical Array", "In Failed Array", "Rebuild In Progress", "Rebuild Aborted",
  ]
  for offset in 0..<16 {
    let event = drive_slot_test_event(offset)
    assert_true(event.deassertion)
    assert_eq(
      event.event_data,
      Bytes::from_array([(0xc0 | offset).to_byte(), 0x12, 0x34]),
    )
    assert_eq(event.discrete_description(), known.get(offset))
    assert_eq(sensor.discrete_state_name(offset), known.get(offset))
  }
}
