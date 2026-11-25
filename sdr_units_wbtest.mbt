///|
fn sdr_with_units(
  flags : Byte,
  base : Byte,
  modifier : Byte,
) -> SdrSensor raise ProtocolError {
  let body : FixedArray[Byte] = FixedArray::make(43, 0)
  body[15] = flags
  body[16] = base
  body[17] = modifier
  body[42] = 0xc0
  let record = decode_sdr_record(
    b"\x01\x00\x51\x01\x2b" + Bytes::from_array(body[:]),
  )
  guard record.sensor() is Some(sensor) else {
    raise invalid("expected Full Sensor SDR")
  }
  sensor
}

///|
test "standard SDR unit labels cover E7 assigned codes without treating reserved numbers as units" {
  for i in 0..<256 {
    assert_eq(sensor_unit(i) is Some(_), i <= 92 && i != 59)
  }
  for
    item in [
      (0, "unspecified"),
      (1, "degrees C"),
      (8, "C"),
      (9, "VA"),
      (10, "cd/m²"),
      (14, "kPa"),
      (17, "CFM"),
      (27, "mil"),
      (33, "cm"),
      (34, "m"),
      (35, "cm³"),
      (42, "cycles"),
      (53, "µF"),
      (54, "Ω"),
      (58, "ppm"),
      (60, "dB"),
      (62, "dB(C)"),
      (65, "color temperature K"),
      (69, "Gbit"),
      (70, "byte"),
      (81, "resets"),
      (85, "packets"),
      (89, "correctable errors"),
      (92, "grams"),
    ] {
    let (code, name) = item
    assert_eq(sensor_unit(code), Some(name))
  }
}

///|
test "standard SDR unit labels compose modifiers and rates without guessing reserved encodings" {
  assert_eq(sdr_with_units(0x18, 85, 0xff).unit(), Some("packets/s"))
  assert_eq(sdr_with_units(0x02, 92, 37).unit(), Some("grams/L"))
  assert_eq(sdr_with_units(0x15, 6, 23).unit(), Some("% Watts*minute/ms"))
  assert_eq(sdr_with_units(0x01, 0, 0).unit(), Some("percent"))
  assert_eq(sdr_with_units(0x00, 59, 0).unit(), None)
  assert_eq(sdr_with_units(0x02, 37, 59).unit(), None)
  assert_eq(sdr_with_units(0x06, 14, 35).unit(), None)
  assert_eq(sdr_with_units(0x38, 14, 35).unit(), None)
}
