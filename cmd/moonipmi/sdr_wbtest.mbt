///|
test "Compact Entity Presence records render short, extended and CSV rows" {
  // Compact SDR for sensor 31h ("Bay"), local owner 20h, entity 7.2.
  let record = @ipmi.decode_sdr_record(
    Bytes::from_array([
      1, 0, 0x51, 2, 30, 0x20, 0, 0x31, 7, 2, 0, 0, 0x25, 0x6f, 0, 0, 0, 0, 7, 0,
      0xc0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xc3, b'B', b'a', b'y',
    ]),
  )
  guard record.sensor() is Some(sensor) else { fail("missing Compact sensor") }
  assert_eq(sensor.read_support(), None)
  assert_eq(sensor.discrete_state_name(3), None)
  assert_eq(sensor_event_text(sensor, b"\x08"), "0x8")
  let command = @ipmi.ReadCommand::GetSensorReading(sensor.number)
  assert_eq(command.encode(0), b"\x20\x10\xd0\x81\x00\x2d\x31\x21")
  for (mask, label) in [(0, ""), (1, "Present"), (2, "Absent"), (4, "Disabled")] {
    // Successful Get Sensor Reading, raw value zero and scanning enabled.
    let wire = Bytes::from_array([
      0x81,
      0x14,
      0x6b,
      0x20,
      0,
      0x2d,
      0,
      0,
      0xc0,
      mask.to_byte(),
      0,
      (0xf3 - mask).to_byte(),
    ])
    let reading = command.decode(wire, 0).sensor_reading()
    let result : SensorResult = { sensor, reading, thresholds: None, }
    assert_eq(
      sdr_list_text(result),
      "Bay              | 0x00              | ok\n",
    )
    assert_eq(
      sdr_extended_text(result),
      "Bay              | 31h | ok  |  7.2 | \{label}\n",
    )
    assert_eq(sdr_discrete_csv(result), "Bay,31h,ok,7.2,\{label}\n")
  }
}
