///|
test "stored fixed hysteresis reads Full and Compact fields independently" {
  for (compact, pos, neg) in [(false, b'\x83', b'\x00'), (true, b'\x00', b'\x81')] {
    let sdr = saved_threshold_record(0x30, compact~).to_array()
    // One-based whole-record positions in Tables 43-1 and 43-2.
    let positive_byte = if compact { 26 } else { 43 }
    sdr[positive_byte - 1] = pos
    sdr[positive_byte] = neg
    let stored = decode_stored_sensor_hysteresis(Bytes::from_array(sdr))
    assert_eq((stored.record_id, stored.sensor_number), (0x99, 0x34))
    guard stored.declaration is FixedCounts(counts) else { fail("expected fixed counts") }
    assert_eq((counts.positive_raw, counts.negative_raw), (pos, neg))
  }
}

///|
test "stored hysteresis only exposes counts for a fixed declaration" {
  for mode in [0x00, 0x10, 0x20] {
    let stored = decode_stored_sensor_hysteresis(saved_threshold_record(mode.to_byte()))
    let expected = match stored.declaration {
      NoneOrUnspecified => 0x00
      Readable => 0x10
      ReadableSettable => 0x20
      FixedCounts(_) => fail("unexpected fixed counts")
    }
    assert_eq(expected, mode)
  }
}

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
