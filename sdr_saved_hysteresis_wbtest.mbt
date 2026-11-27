///|
test "saved hysteresis retains both directional counts for a Full threshold sensor" {
  let saved = decode_saved_sensor_hysteresis(
    saved_threshold_record(0x20),
    b"\x10\x25\x34\xff",
    b"\x14\x25\x00\x03\x07",
  )
  assert_eq(saved.record_id, 0x99)
  assert_eq(saved.sensor_number, b'\x34')
  assert_eq(saved.reported, { positive_raw: 3, negative_raw: 7 })
}

///|
test "saved hysteresis preserves zero and an unsigned Compact count" {
  let saved = decode_saved_sensor_hysteresis(
    saved_threshold_record(0x10, compact=true),
    b"\x10\x25\x34\xff",
    b"\x14\x25\x00\x00\x81",
  )
  assert_eq(saved.reported, { positive_raw: 0, negative_raw: 0x81 })
}
