///|
test "saved event enables retain independent directional masks" {
  let sdr = saved_reading_record().to_array()
  sdr[12] = 0x01 // Temperature sensor.
  // The stored support masks include more events than the saved enable masks.
  for i, byte_ in b"\x0f\x03\x0f\x03" { sdr[14 + i] = byte_ }
  let saved = decode_saved_sensor_event_enables(
    Bytes::from_array(sdr), b"\x10\x29\x34", b"\x14\x29\x00\x40\x01\x02\x04\x01",
  )
  assert_eq((saved.record_id, saved.sensor_number), (0x99, 0x34))
  assert_false(saved.reported.messages_enabled)
  assert_true(saved.reported.scanning_enabled)
  assert_eq(saved.reported.assertion_raw, b"\x01\x02")
  assert_eq(saved.reported.deassertion_raw, b"\x04\x01")
}

///|
test "saved event enables distinguish omitted masks from reported zero" {
  let sdr = saved_reading_record(compact=true).to_array()
  sdr[12] = 0x01
  let record = Bytes::from_array(sdr)
  let request = b"\x10\x29\x34"
  let flags = decode_saved_sensor_event_enables(record, request, b"\x14\x29\x00\x40").reported
  assert_true(flags.scanning_enabled)
  assert_false(flags.messages_enabled)
  assert_true(flags.assertion_raw.is_empty() && flags.deassertion_raw.is_empty())
  let zero = decode_saved_sensor_event_enables(
    record, request, b"\x14\x29\x00\xc0\x00\x00\x00\x00",
  ).reported
  assert_true(zero.messages_enabled && zero.scanning_enabled)
  assert_eq(zero.assertion_raw, b"\x00\x00")
  assert_eq(zero.deassertion_raw, b"\x00\x00")
}
