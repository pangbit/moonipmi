///|
fn full_sensor_test(
  format~ : Int32 = 0,
  m~ : Int32 = 1,
  b~ : Int32 = 0,
  exp~ : Int32 = 0,
  linear~ : Int32 = 0,
) -> SdrSensor raise {
  let d : Array[Byte] = Array::make(47, 0)
  d[0] = 0x20
  d[2] = 0x2a
  d[4] = 0x81
  d[7] = 1
  d[8] = 1
  d[15] = byte(format << 6)
  d[16] = 1
  d[18] = byte(linear)
  d[19] = byte(m)
  d[20] = byte((m >> 2) & 0xc0)
  d[21] = byte(b)
  d[22] = byte((b >> 2) & 0xc0)
  d[24] = byte(exp)
  d[42] = 0xc4
  for i in 0..<4 {
    d[43 + i] = b"Temp"[i]
  }
  let record : SdrRecord = {
    record_id: 1,
    record_type: 1,
    data: Bytes::from_array(d),
  }
  guard record.sensor() is Some(sensor) else { fail("missing full sensor") }
  sensor
}

///|
fn reading_test(
  raw : Int32,
  flags~ : Int32 = 0xc0,
  status~ : Bytes = b"\x00\x00",
) -> SensorReading raise ProtocolError {
  let d = [byte(raw), byte(flags)]
  append(d, status)
  Response::{ completion_code: 0, data: Bytes::from_array(d), }.sensor_reading()
}

///|
test "Full Sensor parses signed factors exponents and local identity" {
  let s = full_sensor_test(m=-512, b=511, exp=0x87)
  assert_eq(
    s.conversion,
    Some({
      linearization: 0,
      m: -512,
      b: 511,
      b_exponent: 7,
      result_exponent: -8,
    }),
  )
  assert_eq(s.name, Some("Temp"))
  assert_eq(s.raw_name, b"Temp")
  assert_eq(s.number, 0x2a)
  assert_eq(s.entity_instance, 1)
  assert_eq(s.logical_entity, true)
  assert_eq(s.read_support(), None)
  assert_eq(s.unit(), Some("degrees C"))
}

///|
test "common engineering values and signed raw formats" {
  assert_eq(full_sensor_test().value(reading_test(42)), Numeric(42.0))
  assert_eq(full_sensor_test(exp=0xf0).value(reading_test(120)), Numeric(12.0))
  assert_eq(full_sensor_test(m=60).value(reading_test(100)), Numeric(6000.0))
  assert_eq(
    full_sensor_test(m=2, b=-10).value(reading_test(80)),
    Numeric(150.0),
  )
  assert_eq(full_sensor_test(format=2).value(reading_test(246)), Numeric(-10.0))
  assert_eq(full_sensor_test(format=1).value(reading_test(245)), Numeric(-10.0))
  assert_eq(full_sensor_test(format=1).value(reading_test(255)), Numeric(0.0))
  assert_eq(
    full_sensor_test(format=2).value(reading_test(128)),
    Numeric(-128.0),
  )
  assert_eq(
    full_sensor_test(b=2, exp=0x11).value(reading_test(3)),
    Numeric(230.0),
  )
}

///|
test "unavailable disabled discrete and unsupported conversion stay explicit" {
  let s = full_sensor_test()
  assert_eq(s.value(reading_test(238, flags=0xe0)), Unavailable)
  assert_eq(s.value(reading_test(238, flags=0x80)), ScanningDisabled)
  assert_eq(s.value(reading_test(42, flags=0x40)), Numeric(42.0))
  assert_eq(full_sensor_test(format=3).value(reading_test(42)), Discrete)
  for linear in [0x0c, 0x70, 0x7f, 0x80] {
    assert_eq(
      full_sensor_test(linear~).value(reading_test(42)),
      Unsupported("nonlinear/OEM sensor conversion is not implemented"),
    )
  }
}

///|
test "Full SDR fixed formulas apply after signed analog scaling" {
  for (linear, format, raw, expected) in [
    (0, 0, 75, 75.0),
    (1, 0, 2, 0.6931471805599453),
    (2, 0, 100, 2.0),
    (3, 0, 8, 3.0),
    (4, 0, 1, 2.718281828459045),
    (5, 0, 3, 1000.0),
    (6, 0, 4, 16.0),
    (7, 0, 4, 0.25),
    (8, 2, 253, 9.0),
    (9, 1, 251, -64.0),
    (10, 0, 49, 7.0),
    (11, 2, 229, -3.0),
  ] {
    let sensor = full_sensor_test(format~, linear~)
    guard sensor.value(reading_test(raw)) is Numeric(value) else {
      fail("expected numeric fixed SDR value for code \{linear}")
    }
    assert_true((value - expected).abs() < 0.000000001)
    assert_eq(sensor.engineering_value(byte(raw)), Some(value))
    if linear != 0 {
      assert_eq(sensor.linear_value(byte(raw)), None)
    }
  }
  // (2 * 40 + 2 * 10) * 0.1 = 10, and only then apply log10.
  let scaled = full_sensor_test(m=2, b=2, exp=0xf1, linear=2)
  assert_eq(scaled.engineering_value(40), Some(1.0))
}

///|
test "Full SDR fixed formulas reject invalid domains overflow and underflow" {
  for (linear, raw, m) in [
    (1, 0, 1), (2, 0xff, 1), (3, 0xff, 1), (7, 0, 1), (10, 0xff, 1),
    (4, 127, 10), (5, 127, 10), (6, 127, 10),
    (4, 128, 10), (5, 128, 10), (6, 128, 10),
  ] {
    let sensor = full_sensor_test(format=2, m~, linear~)
    assert_eq(sensor.engineering_value(byte(raw)), None)
    assert_eq(
      sensor.value(reading_test(raw)),
      Unsupported("fixed SDR conversion is undefined or out of range"),
    )
    assert_eq(sensor.value(reading_test(raw, flags=0xe0)), Unavailable)
  }
}

///|
test "Compact Sensor does not invent analog values or shared instances" {
  let d : Array[Byte] = Array::make(28, 0)
  d[0] = 0x20
  d[7] = 5
  d[8] = 0x6f
  d[15] = 0xc0
  d[26] = 0xc1
  d[27] = 0x43
  let record : SdrRecord = {
    record_id: 7,
    record_type: 2,
    data: Bytes::from_array(d),
  }
  guard record.sensor() is Some(s) else { fail("missing compact sensor") }
  assert_eq(s.name, Some("C"))
  assert_eq(s.value(reading_test(0)), Discrete)
  assert_eq(s.state(reading_test(0, status=b"\x01\x80")), Discrete(1))
  assert_eq(s.discrete_state_name(0), Some("General Chassis intrusion"))
  assert_eq(s.discrete_state_name(7), None)
  let processor = { ..s, sensor_type: 7, }
  assert_eq(processor.discrete_state_name(1), Some("Thermal Trip"))
  assert_eq(
    processor.discrete_state_name(12),
    Some("Correctable machine check error"),
  )
  for offset in [13, 14, 15] {
    assert_eq(processor.discrete_state_name(offset), None)
  }
  let shared = { ..s, sharing_count: 2, }
  assert_true(shared.read_support() != None)
  assert_eq(
    shared.value(reading_test(0)),
    Unsupported("shared Compact Sensor expansion is not implemented"),
  )
}

///|
test "unknown routing names unit encodings and record types are not guessed" {
  let s = full_sensor_test()
  for
    changed in [
      { ..s, owner_id: 0x22, },
      { ..s, owner_channel: 1, },
      { ..s, owner_lun: 1, },
    ] {
    assert_true(changed.read_support() != None)
  }
  assert_eq(SdrSensor::{ ..s, base_unit: 255, }.unit(), None)
  assert_eq(SdrSensor::{ ..s, unit_flags: 6, }.unit(), None)
  assert_eq(SdrSensor::{ ..s, unit_flags: 56, }.unit(), None)
  assert_eq(
    SdrSensor::{ ..s, unit_flags: 1, base_unit: 0, }.unit(),
    Some("percent"),
  )
  assert_eq(
    SdrSensor::{ ..s, unit_flags: 2, base_unit: 6, modifier_unit: 4, }.unit(),
    Some("Watts/Volts"),
  )
  assert_eq(
    SdrSensor::{ ..s, unit_flags: 24, base_unit: 7, }.unit(),
    Some("Joules/s"),
  )
  let unknown = decode_sdr_record(b"\x01\x00\x51\xc0\x01\xff")
  assert_eq(unknown.sensor(), None)
  assert_eq(unknown.data, b"\xff")
  let bytes : Array[Byte] = Array::make(44, 0)
  bytes[42] = 0x81
  bytes[43] = 0x41
  let record : SdrRecord = {
    record_id: 1,
    record_type: 1,
    data: Bytes::from_array(bytes),
  }
  guard record.sensor() is Some(encoded) else { fail("missing sensor") }
  assert_eq(encoded.name, None)
  assert_eq(encoded.name_encoding, 2)
  assert_eq(encoded.raw_name, b"A")
}

///|
test "threshold masks retain severity and missing status is not healthy" {
  let s = full_sensor_test()
  for
    (mask, status) in [
      (0, "ok"),
      (1, "nc"),
      (8, "nc"),
      (2, "cr"),
      (16, "cr"),
      (4, "nr"),
      (32, "nr"),
      (63, "nr"),
    ] {
    let state = s.state(
      reading_test(42, status=Bytes::from_array([byte(mask)])),
    )
    assert_eq(state, Threshold(mask))
    assert_eq(state.threshold_status(), Some(status))
  }
  assert_eq(s.state(reading_test(42, status=b"")), MissingStatus)
  assert_eq(s.state(reading_test(42, flags=0xe0)), Unavailable)
  assert_eq(s.state(reading_test(42, flags=0x80)), ScanningDisabled)
  assert_eq(SensorState::MissingStatus.threshold_status(), None)
  let discrete = SdrSensor::{ ..s, event_type: 0x6f, }
  assert_eq(discrete.state(reading_test(42, status=b"")), MissingStatus)
  assert_eq(discrete.state(reading_test(42, status=b"\x01")), Discrete(1))
  assert_eq(discrete.state(reading_test(42, status=b"\x01\x80")), Discrete(1))
}

///|
test "malformed SDR records and partial responses fail closed" {
  for
    d in [
      b"", b"\x01\x00\x51\x01", b"\x01\x00\x50\xc0\x00", b"\x01\x00\x51\xc0\x01",
    ] {
    rejected(() => ignore(decode_sdr_record(d)))
  }
  for (kind, size) in [(1, 42), (2, 26), (1, 44)] {
    let r : SdrRecord = {
      record_id: 1,
      record_type: kind,
      data: Bytes::make(size, 0),
    }
    rejected(() => ignore(r.sensor()))
  }
  rejected(() => {
    ignore(sdr_chunk({ completion_code: 0, data: b"\xff\xff\x00", }, 5))
  })
  rejected(() => ignore(sdr_chunk({ completion_code: 0xc5, data: b"", }, 5)))
  assert_eq(sdr_request(0x1234, 0x5678, 245, 15), b"\x34\x12\x78\x56\xf5\x0f")
}

///|
test "SDR repository info parses count capabilities and timestamps" {
  let response : Response = {
    completion_code: 0,
    data: b"\x51\x03\x00\xff\xff\x01\x02\x03\x04\x05\x06\x07\x08\x02",
  }
  let info = response.sdr_repository_info()
  assert_eq(info.record_count, 3)
  assert_eq(info.last_addition, 0x04030201U)
  assert_eq(info.last_erase, 0x08070605U)
  assert_eq(info.operations, 2)
  for length in [0, 13, 15] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: Bytes::make(length, 0), }.sdr_repository_info(),
      )
    })
  }
}

///|
test "sensor thresholds retain readable settings and share linear conversion" {
  let response : Response = {
    completion_code: 0,
    data: b"\x3f\x0a\x14\x1e\x28\x32\x3c",
  }
  let thresholds = response.sensor_thresholds()
  assert_eq(thresholds.readable_mask, 0x3f)
  assert_eq(thresholds.lower_noncritical, 10)
  assert_eq(thresholds.lower_critical, 20)
  assert_eq(thresholds.lower_nonrecoverable, 30)
  assert_eq(thresholds.upper_noncritical, 40)
  assert_eq(thresholds.upper_critical, 50)
  assert_eq(thresholds.upper_nonrecoverable, 60)
  let sensor = full_sensor_test(m=2, b=-10)
  assert_eq(sensor.linear_value(80), Some(150.0))
  assert_eq(full_sensor_test(format=1).linear_value(245), Some(-10.0))
  assert_eq(full_sensor_test(format=3).linear_value(42), None)
  assert_eq(full_sensor_test(linear=1).linear_value(42), None)
  assert_eq(SdrSensor::{ ..sensor, record_type: 2, }.linear_value(42), None)
  for length in [0, 6, 8] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: Bytes::make(length, 0), }.sensor_thresholds(),
      )
    })
  }
  rejected(() => {
    ignore(
      Response::{ completion_code: 0xc1, data: Bytes::make(7, 0), }.sensor_thresholds(),
    )
  })
}
