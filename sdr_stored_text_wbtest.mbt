///|
test "saved SDR Latin-1 names keep reserved forms and controls unrendered" {
  assert_eq(decode_sdr_latin1_name(0xc4, b"Caf\xe9"), Some("Café"))
  assert_eq(decode_sdr_latin1_name(0xc2, b"\xe9\xff"), Some("éÿ"))
  for (code, raw) in [
    (0xc0, b""), (0xc1, b"\xe9"), (0xc2, b"abx"), (0xc2, b"a\x85"),
    (0xe2, b"\xe9X"), (0x82, b"\xe9X"), (0x42, b"\xe9X"),
    (0x02, b"\xe9X"), (0xdf, Bytes::make(31, 65)), (0xd1, Bytes::make(17, 65)),
  ] {
    assert_eq(decode_sdr_latin1_name(code.to_byte(), raw), None)
  }
}

///|
test "saved SDR Latin-1 names do not change live sensor selection names" {
  let d : Array[Byte] = Array::make(27, 0)
  d[0] = 0x20
  d[2] = 0x31
  d[26] = 0xc4
  let data = Bytes::from_array(d) + b"Caf\xe9"
  let record = SdrRecord::{ record_id: 1, record_type: 2, data }
  guard record.sensor() is Some(sensor) else { fail("expected Compact sensor metadata") }
  assert_eq(sensor.name, None)
  assert_eq(sensor.raw_name, b"Caf\xe9")
  assert_eq(decode_sdr_latin1_name(data[26], sensor.raw_name), Some("Café"))
}
