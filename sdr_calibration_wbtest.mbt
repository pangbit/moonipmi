///|
fn calibration_record(
  analog : Byte,
  flags : Byte,
  packed_accuracy : Byte,
) -> SdrRecord raise ProtocolError {
  let body : FixedArray[Byte] = FixedArray::make(43, 0)
  body[15] = analog << 6
  let metadata : Array[Byte] = [
    0x70, 0xfe, 0xd5, 0xef, 0xe5, packed_accuracy, 0xba, flags, 0x00, 0x90, 0x55,
    0xfe, 0x01,
  ]
  for i, value in metadata {
    body[18 + i] = value
  }
  body[42] = 0xc0
  decode_sdr_record(b"\x34\x12\x51\x01\x2b" + Bytes::from_array(body[:]))
}

///|
test "stored calibration keeps signed factors and independent declared range flags" {
  for raw_flags in 0..<256 {
    let flags = raw_flags.to_byte()
    let record = calibration_record(2, flags, 0xaa)
    guard record.stored_calibration() is Some(data) else {
      fail("expected stored analog calibration")
    }
    assert_eq(data.analog_format, 2)
    assert_eq(data.conversion, {
      linearization: 0x70,
      m: -2,
      b: -17,
      b_exponent: -6,
      result_exponent: -5,
    })
    assert_eq(data.tolerance_half_counts, 21)
    assert_eq(data.accuracy_base_hundredths_percent, 677)
    assert_eq(data.accuracy_exponent, 2)
    assert_eq(data.direction_raw, 2)
    assert_eq(data.direction_label(), Some("output"))
    assert_eq(data.characteristics_flags_raw, flags)
    assert_eq(data.nominal_raw, if (flags & 1) == 1 { Some(0) } else { None })
    assert_eq(
      data.normal_max_raw,
      if (flags & 2) == 2 {
        Some(0x90)
      } else {
        None
      },
    )
    assert_eq(
      data.normal_min_raw,
      if (flags & 4) == 4 {
        Some(0x55)
      } else {
        None
      },
    )
    assert_eq((data.sensor_max_raw, data.sensor_min_raw), (0xfe, 0x01))
    assert_eq(data.raw, slice(record.data, 18, 31))
  }
}

///|
test "stored calibration does not treat discrete records or reserved directions as known" {
  let labels = [
    Some("unspecified or not applicable"),
    Some("input"),
    Some("output"),
    None,
  ]
  for i, label in labels {
    guard calibration_record(1, 0, (0xac | i).to_byte()).stored_calibration()
      is Some(data) else {
      fail("expected stored one's-complement format")
    }
    assert_eq(data.direction_raw.to_int(), i)
    assert_eq(data.direction_label(), label)
    assert_eq(data.accuracy_exponent, 3)
    assert_eq(data.accuracy_base_hundredths_percent, 677)
  }
  assert_eq(calibration_record(3, 0xff, 0xff).stored_calibration(), None)
  assert_eq(
    decode_sdr_record(b"\x00\x00\x51\x02\x00").stored_calibration(),
    None,
  )
  assert_eq(
    decode_sdr_record(b"\x00\x00\x51\xc0\x00").stored_calibration(),
    None,
  )
  try decode_sdr_record(b"\x00\x00\x51\x01\x00").stored_calibration() catch {
    ProtocolError(message) =>
      assert_eq(message, "truncated Full/Compact Sensor SDR")
  } noraise {
    _ => fail("malformed Full Sensor SDR accepted")
  }
}
