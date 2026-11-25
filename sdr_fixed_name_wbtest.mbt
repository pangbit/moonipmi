///|
fn fixed_name_record(
  kind : Int32,
  code : Byte,
  name_field : Bytes,
) -> SdrRecord {
  let id_at = if kind == 1 { 42 } else { 26 }
  let payload = Bytes::make(id_at, 0) + Bytes::from_array([code]) + name_field
  { record_id: 17, record_type: kind, data: payload, }
}

///|
test "fixed SDR ID fields keep only the named bytes and preserve the raw padding" {
  for kind in [1, 2] {
    let name = b"Outlet"
    let body = name + Bytes::make(16 - name.length(), 0)
    let record = fixed_name_record(kind, 0xc6, body)
    guard record.sensor() is Some(sensor) else {
      fail("expected fixed-length sensor")
    }
    assert_eq(sensor.name, Some("Outlet"))
    assert_eq(sensor.raw_name, name)
    assert_eq(decode_sdr_record(record.captured_bytes()), record)
  }
  let empty_name = fixed_name_record(2, 0xc0, Bytes::make(16, 0))
    .sensor()
    .unwrap()
  assert_eq(empty_name.raw_name, b"")
}

///|
test "fixed SDR ID fields do not guess conflicting lengths or packed encodings" {
  for
    (kind, code, body) in [
      (1, 0xc2, b"AB\x00"),
      (2, 0xc2, b"AB" + Bytes::make(13, 0) + b"\xff"),
      (2, 0xe2, b"AB" + Bytes::make(14, 0)),
      (2, 0x82, b"AB" + Bytes::make(14, 0)),
      (1, 0xc3, b"AB"),
    ] {
    let record = fixed_name_record(kind, code.to_byte(), body)
    try record.sensor() catch {
      ProtocolError(message) =>
        assert_eq(message, "invalid SDR sensor ID length")
    } noraise {
      _ => fail("unknown name padding was accepted")
    }
  }
}
