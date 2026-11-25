///|
test "processor states share existing Compact labels in historical records" {
  let sensor = presence_sensor(7, 0x6f)
  let labels = [
    "IERR", "Thermal Trip", "FRB1/BIST failure", "FRB2/Hang in POST failure", "FRB3/Processor startup/init failure",
    "Configuration Error", "SM BIOS Uncorrectable CPU-complex Error", "Presence detected",
    "Disabled", "Terminator presence detected", "Throttled", "Uncorrectable machine check exception",
    "Correctable machine check error",
  ]
  for offset in 0..<16 {
    let raw = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04\x07\x31\xef" +
      Bytes::from_array([(0xc0 | offset).to_byte(), 0x17, 0x81])
    guard decode_sel_record(raw).event() is Some(event) else {
      fail("expected synthetic Processor event")
    }
    assert_true(event.deassertion)
    assert_eq(
      event.event_data,
      Bytes::from_array([(0xc0 | offset).to_byte(), 0x17, 0x81]),
    )
    assert_eq(event.discrete_description(), labels.get(offset))
    assert_eq(sensor.discrete_state_name(offset), labels.get(offset))
  }
}
