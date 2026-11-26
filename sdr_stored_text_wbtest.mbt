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

///|
fn sdr_packed_name_record(
  kind : Byte,
  code : Byte,
  payload : Bytes,
) -> SdrRecord raise ProtocolError {
  let at = match kind {
    1 => 42
    2 => 26
    3 => 11
    _ => 10
  }
  let body = Bytes::make(at, 0) + Bytes::from_array([code]) + payload
  decode_sdr_record(
    b"\x1f\x00\x51" + Bytes::from_array([kind, body.length().to_byte()]) + body,
  )
}

///|
test "saved SDR BCD Plus names follow the recorded character count" {
  // OpenIPMI 2.0.36 independently encoded these names from plain text.
  let kinds : Array[Byte] = [1, 2, 3, 0x10, 0x11, 0x12]
  for kind in kinds {
    let odd = sdr_packed_name_record(kind, 0x45, b"\x21\x0d\x03")
    assert_eq(odd.stored_bcd_plus_name(), Some("12:03"))
    assert_eq(odd.stored_packed_ascii_name(), None)
    let even = sdr_packed_name_record(kind, 0x46, b"\xb1\xfe\xca")
    assert_eq(even.stored_bcd_plus_name(), Some("1-,_ ."))
  }
  assert_eq(sdr_packed_name_record(2, 0x40, b"").stored_bcd_plus_name(), None)
  assert_eq(sdr_packed_name_record(2, 0xc3, b"PSU").stored_bcd_plus_name(), None)
}

///|
test "saved packed SDR names use declared characters and the published byte order" {
  let supported : Array[Byte] = [1, 2, 3, 0x10, 0x11, 0x12]
  for kind in supported {
    let record = sdr_packed_name_record(kind, 0x84, b"\x29\xdc\xa6")
    assert_eq(record.stored_packed_ascii_name(), Some("IPMI"))
    let expected_end = b"\x84\x29\xdc\xa6"
    assert_eq(
      slice(record.data, record.data.length() - 4, record.data.length()),
      expected_end,
    )
  }
  assert_eq(
    sdr_packed_name_record(1, 0x81, b"\xe9").stored_packed_ascii_name(),
    Some("I"),
  )
  assert_eq(
    sdr_packed_name_record(2, 0x82, b"\x29\xfc").stored_packed_ascii_name(),
    Some("IP"),
  )
  assert_eq(
    sdr_packed_name_record(3, 0x83, b"\x29\xdc\xce").stored_packed_ascii_name(),
    Some("IPM"),
  )
  let zeroes = Bytes::make(16, 0)
  assert_eq(
    sdr_packed_name_record(1, 0x95, zeroes).stored_packed_ascii_name(),
    Some("                     "),
  )
  assert_eq(
    sdr_packed_name_record(1, 0x96, zeroes).stored_packed_ascii_name(),
    None,
  )
}

///|
test "saved packed SDR names keep other encodings, sizes and extra bytes opaque" {
  let data = b"\x29\xdc\xa6"
  let padded = data + Bytes::make(13, 0)
  assert_eq(
    sdr_packed_name_record(1, 0x84, padded).stored_packed_ascii_name(),
    Some("IPMI"),
  )
  assert_eq(
    sdr_packed_name_record(2, 0x84, padded).stored_packed_ascii_name(),
    Some("IPMI"),
  )
  assert_eq(
    sdr_packed_name_record(0x11, 0x84, padded).stored_packed_ascii_name(),
    None,
  )
  let inputs : Array[(Byte, Byte, Bytes)] = [
    (1, 0xa4, data),
    (2, 0x44, data),
    (3, 0x04, data),
    (2, 0xc4, data),
    (2, 0x80, data),
    (2, 0x9f, data),
    (0xc0, 0x84, data),
    (1, 0x84, b"\x29\xdc"),
    (2, 0x84, data + b"\x00"),
    (2, 0x84, slice(padded, 0, 15) + b"\x01"),
    (2, 0x84, padded + b"\x00"),
  ]
  for input in inputs {
    let (kind, code, raw) = input
    assert_eq(
      sdr_packed_name_record(kind, code, raw).stored_packed_ascii_name(),
      None,
    )
  }
  assert_eq(
    decode_sdr_record(b"\x00\x00\x51\x01\x00").stored_packed_ascii_name(),
    None,
  )
}
