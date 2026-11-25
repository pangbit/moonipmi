///|
test "saved event status separates retained bytes, reported availability and declared mode" {
  let request = b"\x10\x2b\x34"
  let modes : Array[Byte] = [0x00, 0x40]
  for index, mode in modes {
    let sdr = saved_threshold_record(mode, compact=index == 1, kind=0x6f)
    for value in 0..<256 {
      let flags = value.to_byte()
      let report = decode_saved_sensor_event_status(
        sdr, request, b"\x14\x2b\x00" + Bytes::from_array([flags]) + b"\x34\x12\x00",
      )
      assert_eq((report.record_id, report.sensor_number), (0x99, 0x34))
      assert_eq(report.auto_rearm_declared, index == 1)
      assert_eq(report.flags_raw, flags)
      assert_eq(report.reported.messages_enabled, value >= 128)
      assert_eq(report.reported.scanning_enabled, ((value >> 6) & 1) == 1)
      assert_eq(report.reported.state_available, ((value >> 5) & 1) == 0)
      assert_eq(report.reported.assertion_raw, b"\x34\x12")
      assert_eq(report.reported.deassertion_raw, b"\x00")
    }
  }
  let short = decode_saved_sensor_event_status(saved_threshold_record(0), request, b"\x14\x2b\x00\xc0\x00")
  assert_eq(short.reported.assertion_raw, b"\x00")
  assert_eq(short.reported.deassertion_raw, b"")
}

///|
test "saved event status refuses mismatched, unavailable commands and malformed frames" {
  let sdr = saved_threshold_record(0)
  let request = b"\x10\x2b\x34"
  let reply = b"\x14\x2b\x00\xc0\x00"
  for item in [
    (sdr + sdr, request, reply, "SDR record length mismatch"),
    (saved_reading_record(sensor_number=0xff), request, reply, "reserved sensor number"),
    (saved_reading_record(compact=true, sharing=2), request, reply, "shared Compact Sensor expansion is not implemented"),
    (sdr, b"\x10\x29\x34", reply, "expected a saved direct LUN-0 Get Sensor Event Status request"),
    (sdr, b"\x10\x2b\x35", reply, "saved Get Sensor Event Status number does not match the SDR"),
    (sdr, request, b"\x14\x29\x00", "saved Get Sensor Event Status reply header does not match"),
    (sdr, request, b"\x14\x2b\xc1", "Get Sensor Event Status failed (completion code 193)"),
    (sdr, request, b"\x14\x2b\x00\xc0", "Get Sensor Event Status payload must contain 2..5 bytes"),
    (sdr, request, reply + b"\x00\x00\x00\x00", "saved Get Sensor Event Status reply exceeds eight bytes"),
  ] {
    let (source, query, answer, expected) = item
    try decode_saved_sensor_event_status(source, query, answer) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("unexpected saved sensor event status accepted")
    }
  }
}
