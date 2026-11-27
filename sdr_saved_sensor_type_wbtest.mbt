///|
test "saved sensor type keeps the Full SDR declaration and compares the reply" {
  let sdr = saved_reading_record().to_array()
  sdr[12] = 0x01 // Temperature, threshold.
  let record = Bytes::from_array(sdr)
  let request = b"\x10\x2f\x34"
  let same = decode_saved_sensor_type(record, request, b"\x14\x2f\x00\x01\x01")
  assert_eq((same.record_id, same.declared.number), (0x99, 0x34))
  assert_true(same.matches_sdr())
  let voltage = decode_saved_sensor_type(record, request, b"\x14\x2f\x00\x02\x01")
  assert_eq((voltage.declared.sensor_type, voltage.declared.event_type), (1, 1))
  assert_eq((voltage.reported.sensor_type, voltage.reported.event_type), (0x02, 0x01))
  assert_false(voltage.matches_sdr())
}

///|
test "saved sensor type compares the Compact event code independently" {
  let sdr = saved_reading_record(compact=true, event_type=0x6f).to_array()
  sdr[12] = 0x08 // Power supply, sensor-specific events.
  let saved = decode_saved_sensor_type(
    Bytes::from_array(sdr), b"\x10\x2f\x34", b"\x14\x2f\x00\x08\x08",
  )
  assert_eq((saved.declared.sensor_type, saved.declared.event_type), (8, 0x6f))
  assert_eq(saved.reported.sensor_type, 0x08)
  assert_eq(saved.reported.event_type, 0x08)
  assert_eq(saved.reported.raw_event_type, 0x08)
  assert_false(saved.matches_sdr())
}
