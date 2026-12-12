///|
fn saved_reading_record(
  compact~ : Bool = false,
  owner~ : Byte = 0x20,
  channel_lun~ : Byte = 0,
  sensor_number~ : Byte = 0x34,
  sharing~ : Byte = 0,
  event_type~ : Byte = 1,
  linearization~ : Byte = 0,
  units_raw~ : Byte = 0,
) -> Bytes {
  let last = if compact { 26 } else { 42 }
  let body : FixedArray[Byte] = FixedArray::make(last + 1, 0)
  body[0] = owner
  body[1] = channel_lun
  body[2] = sensor_number
  body[8] = event_type
  body[15] = units_raw
  body[16] = 1
  if compact {
    body[18] = sharing
  } else {
    body[18] = linearization
    body[19] = 2
    body[21] = 1
  }
  body[last] = 0xc0
  b"\x99\x00\x51" + Bytes::from_array([
    if compact { 2 } else { 1 }, (last + 1).to_byte(),
  ]) + Bytes::from_array(body[:])
}

///|
test "saved sensor reading retains flags and raw bytes without making an unavailable reading zero" {
  let sdr = saved_reading_record()
  let request = b"\x10\x2d\x34"
  for n in 0..<256 {
    let flags = n.to_byte()
    let result = decode_saved_sensor_reading(
      sdr, request, b"\x14\x2d\x00\x14" + Bytes::from_array([flags, 0xd5, 0]),
    )
    assert_eq(result.record_id, 0x99)
    assert_eq(result.sensor.number, 0x34)
    assert_eq(result.response_data, Bytes::from_array([0x14, flags, 0xd5, 0]))
    assert_eq(result.reading.reading_available, (flags & 0x20) == 0)
    assert_eq(result.reading.scanning_enabled, (flags & 0x40) != 0)
    assert_eq(result.reading.events_enabled, (flags & 0x80) != 0)
    if (flags & 0x20) != 0 {
      assert_eq(result.interpreted_value(), Unavailable)
      assert_eq(result.reported_state(), Some(Unavailable))
    } else if (flags & 0x40) == 0 {
      assert_eq(result.interpreted_value(), ScanningDisabled)
      assert_eq(result.reported_state(), Some(ScanningDisabled))
    } else {
      assert_eq(result.interpreted_value(), Numeric(41.0))
      assert_eq(result.reported_state(), Some(Threshold(0x15)))
    }
  }
}

///|
test "saved Compact reading keeps presence bits with ASCII or packed sensor names" {
  // Local Entity Presence sensor 0x31 from the saved inventory example.
  let fields = b"\x20\x00\x31\x0a\x01\x63\x40\x25\x6f\x07\x00\x07\x00\x07\x00\xc0" +
    Bytes::make(10, 0)
  for (code, raw, name) in [
    (b'\xc4', b"IPMI", Some("IPMI")),
    (b'\x84', b"\x29\xdc\xa6", None),
  ] {
    let body = fields + Bytes::from_array([code]) + raw
    let record = b"\x02\x00\x51\x02" + Bytes::from_array([body.length().to_byte()]) + body
    let result = decode_saved_sensor_reading(
      record, b"\x10\x2d\x31", b"\x14\x2d\x00\x00\xc0\x01\x00",
    )
    assert_eq(result.sensor.number, b'\x31')
    assert_eq(result.sensor.name_encoding, code.to_int() >> 6)
    assert_eq(result.sensor.raw_name, raw)
    assert_eq(result.sensor.name, name)
    assert_eq(result.response_data, b"\x00\xc0\x01\x00")
    assert_eq(result.reported_state(), Some(Discrete(1)))
  }
}

///|
test "saved readings use packed byte lengths for Full and Compact sensor IDs" {
  let request = b"\x10\x2d\x34"
  let reply = b"\x14\x2d\x00\x14\x40\x00"
  for compact in [false, true] {
    let with_id = fn(code : Byte, raw : Bytes) {
      let data = saved_reading_record(compact~).to_array()
      data[4] = (data[4].to_int() + raw.length()).to_byte()
      data[data.length() - 1] = code
      Bytes::from_array(data) + raw
    }
    for (code, raw) in [(b'\x84', b"\x29\xdc\xa6"), (b'\x45', b"\x21\x0d\x03")] {
      for field in [raw, raw + Bytes::make(13, 0)] {
        let record = with_id(code, field)
        let result = decode_saved_sensor_reading(record, request, reply)
        assert_eq(result.sensor.name, None)
        assert_eq(result.sensor.name_encoding, code.to_int() >> 6)
        assert_eq(result.sensor.raw_name, raw)
        assert_eq(result.interpreted_value(), if compact { Discrete } else { Numeric(41.0) })
        let stored = decode_sdr_record(record)
        assert_eq(stored.captured_bytes(), record)
        assert_eq(stored.stored_calibration() is Some(_), !compact)
        assert_eq(stored.stored_threshold_declarations() is Some(_), !compact)
        let thresholds = decode_saved_sensor_thresholds(
          record, b"\x10\x27\x34", b"\x14\x27\x00\x3f\x01\x02\x03\x04\x05\x06",
        )
        assert_eq(thresholds.sensor_number, 0x34)
        assert_eq(decode_stored_sensor_hysteresis(record).sensor_number, 0x34)
        let enables = decode_saved_sensor_event_enables(
          record, b"\x10\x29\x34", b"\x14\x29\x00\xc0",
        )
        assert_eq(enables.sensor_number, 0x34)
        let status = decode_saved_sensor_event_status(
          record, b"\x10\x2b\x34", b"\x14\x2b\x00\xc0\x00",
        )
        assert_eq(status.sensor_number, 0x34)
        let classification = decode_saved_sensor_type(
          record, b"\x10\x2f\x34", b"\x14\x2f\x00\x00\x01",
        )
        assert_eq(classification.declared.raw_name, raw)
      }
      // A field as long as the character count is not valid zero padding.
      for bad in [
        b"\x01\x02",
        Bytes::make((code & 31).to_int(), 0),
        raw + Bytes::make(12, 0) + b"\x01",
      ] {
        let record = with_id(code, bad)
        rejected(() => ignore(decode_saved_sensor_reading(record, request, reply)))
      }
    }
    for code in [b'\x40', b'\x80'] {
      let empty = decode_saved_sensor_reading(with_id(code, b""), request, reply)
      assert_eq(empty.sensor.raw_name, b"")
      assert_eq(empty.sensor.name, None)
    }
  }
  let event_only = sdr_packed_name_record(3, 0x84, b"\x29\xdc\xa6")
  assert_eq(event_only.saved_reading_sensor(), None)
}

///|
test "saved sensor reading keeps optional, unclassified and dynamic data separate" {
  let request = b"\x10\x2d\x34"
  let discrete = saved_reading_record(compact=true, event_type=0x6f)
  let low_only = decode_saved_sensor_reading(discrete, request, b"\x14\x2d\x00\x1a\x40\x05")
  assert_eq(low_only.interpreted_value(), Discrete)
  assert_eq(low_only.reported_state(), Some(Discrete(0x05)))
  assert_eq(low_only.reading.status_bits, b"\x05")
  let both = decode_saved_sensor_reading(discrete, request, b"\x14\x2d\x00\x1a\x40\x05\xd3")
  assert_eq(both.reported_state(), Some(Discrete(0x5305)))
  assert_eq(both.reading.status_bits, b"\x05\xd3")
  let missing = decode_saved_sensor_reading(discrete, request, b"\x14\x2d\x00\x1a\x40")
  assert_eq(missing.reported_state(), Some(MissingStatus))
  let unknown = decode_saved_sensor_reading(saved_reading_record(compact=true, event_type=0x70), request, b"\x14\x2d\x00\x1a\x40\x00")
  assert_eq(unknown.reported_state(), None)
  assert_eq(unknown.response_data, b"\x1a\x40\x00")
  let dynamic = decode_saved_sensor_reading(saved_reading_record(linearization=0x70), request, b"\x14\x2d\x00\x1a\x40\x00")
  assert_true(dynamic.interpreted_value() is Unsupported(_))
  assert_eq(dynamic.reported_state(), Some(Threshold(0)))
}

///|
test "saved sensor reading rejects wrong source shape, selectors and reply layout" {
  let sdr = saved_reading_record()
  let request = b"\x10\x2d\x34"
  let reply = b"\x14\x2d\x00\x14\x40\x00"
  for item in [
    (sdr + sdr, request, reply, "SDR record length mismatch"),
    (b"\x00\x00\x51\x03\x00", request, reply, "saved Get Sensor Reading requires a Full or Compact Sensor SDR"),
    (saved_reading_record(channel_lun=1), request, reply, "unsupported sensor owner/channel/LUN; bridging is not implemented"),
    (saved_reading_record(owner=0x22), request, reply, "unsupported sensor owner/channel/LUN; bridging is not implemented"),
    (saved_reading_record(compact=true, sharing=2), request, reply, "shared Compact Sensor expansion is not implemented"),
    (sdr, b"\x10\x2d\x35", reply, "saved Get Sensor Reading number does not match the SDR"),
    (sdr, b"\x10\x2d", reply, "expected a saved direct LUN-0 Get Sensor Reading request"),
    (sdr, b"\x11\x2d\x34", reply, "expected a saved direct LUN-0 Get Sensor Reading request"),
    (saved_reading_record(sensor_number=0xff), b"\x10\x2d\xff", reply, "expected a saved direct LUN-0 Get Sensor Reading request"),
    (sdr, request, b"\x14\x2c\x00", "saved Get Sensor Reading reply header does not match"),
    (sdr, request, reply + b"\x00\x00", "saved Get Sensor Reading reply exceeds seven bytes"),
    (sdr, request, reply + b"\x01", "saved threshold reading has a nonzero discrete-only status byte"),
    (sdr, request, b"\x14\x2d\xc1", "Get Sensor Reading failed (completion code 193)"),
    (sdr, request, b"\x14\x2d\x00\x01", "Get Sensor Reading payload must contain 2..4 bytes"),
  ] {
    let (record, query, response, expected) = item
    try decode_saved_sensor_reading(record, query, response) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("mismatched saved sensor exchange accepted")
    }
  }
}

///|
test "saved sensor reading applies signed dynamic factors only to the matching usable raw byte" {
  let result = decode_saved_sensor_reading(
    saved_reading_record(linearization=0x70, units_raw=0x80),
    b"\x10\x2d\x34",
    b"\x14\x2d\x00\xfe\x40\xd5",
  )
  let factor_reply = b"\x14\x23\x00\x42\xfe\xc5\xff\xc0\x00\x00"
  let converted = result.with_saved_factors(b"\x10\x23\x34\xfe", factor_reply)
  assert_eq(converted.value, 3.0)
  assert_eq(converted.factors.next_reading, 0x42)
  assert_eq(converted.factors.raw, b"\x42\xfe\xc5\xff\xc0\x00\x00")
  assert_eq((converted.factors.m, converted.factors.b), (-2, -1))
  assert_eq(converted.factors.tolerance_half_counts, 5)
  assert_eq(result.reported_state(), Some(Threshold(0x15)))
  assert_true(result.interpreted_value() is Unsupported(_))
}

///|
test "saved sensor reading refuses incomplete, unsupported and mismatched factor pairs" {
  let request = b"\x10\x2d\x34"
  let input = b"\x14\x2d\x00\xfe\x40\xd5"
  let reply = b"\x14\x23\x00\x42\xfe\xc5\xff\xc0\x00\x00"
  let dynamic = saved_reading_record(linearization=0x70)
  let factors = b"\x10\x23\x34\xfe"
  let current = decode_saved_sensor_reading(dynamic, request, input)
  let stopped = decode_saved_sensor_reading(dynamic, request, b"\x14\x2d\x00\xfe\x80\xd5")
  let unavailable = decode_saved_sensor_reading(dynamic, request, b"\x14\x2d\x00\xfe\xe0\xd5")
  let fixed = decode_saved_sensor_reading(saved_reading_record(), request, input)
  let vendor = decode_saved_sensor_reading(saved_reading_record(linearization=0x71), request, input)
  for row in [
    (stopped, factors, reply, "saved reading has no available scanned sample to apply factors"),
    (unavailable, factors, reply, "saved reading has no available scanned sample to apply factors"),
    (fixed, factors, reply, "saved reading factors require a standard 0x70 Full analog threshold sensor"),
    (vendor, factors, reply, "saved reading factors require a standard 0x70 Full analog threshold sensor"),
    (current, b"\x10\x23\x34", reply, "expected a saved direct LUN-0 Get Sensor Reading Factors request"),
    (current, b"\x10\x24\x34\xfe", reply, "expected a saved direct LUN-0 Get Sensor Reading Factors request"),
    (current, b"\x10\x23\x35\xfe", reply, "saved reading factor sensor number or raw sample does not match"),
    (current, b"\x10\x23\x34\x42", reply, "saved reading factor sensor number or raw sample does not match"),
    (current, factors, b"\x15\x23\x00", "saved Get Sensor Reading Factors reply header does not match"),
    (current, factors, b"\x14\x23\xc1", "Get Sensor Reading Factors failed (completion code 193)"),
    (current, factors, b"\x14\x23\x00\x00", "Get Sensor Reading Factors payload must contain 7 bytes"),
    (current, factors, reply + b"\x00", "saved Get Sensor Reading Factors reply exceeds ten bytes"),
  ] {
    let (sample, query, response, expected) = row
    try sample.with_saved_factors(query, response) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("mismatched saved reading factors accepted")
    }
  }
}
