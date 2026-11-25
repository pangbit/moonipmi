///|
fn health_report(sensor : Byte, rev : Byte, typ : Byte, data : Bytes) -> SelEvent raise {
  let head = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00"
  let body = Bytes::from_array([rev, sensor, 0x31, typ])
  guard decode_sel_record(head + body + data).event() is Some(event) else {
    fail("expected synthetic management subsystem health event")
  }
  event
}

///|
test "management history distinguishes reported intentional offline from unavailability" {
  let sdr = presence_sensor(0x28, 0x6f)
  for offset in 0..<16 {
    let event = health_report(0x28, 4, 0xef, Bytes::from_array([offset.to_byte(), 0xff, 0xff]))
    assert_eq(event.discrete_description(), sdr.discrete_state_name(offset))
    assert_eq(event.discrete_description() is Some(_), offset < 6)
    assert_true(event.deassertion)
  }
  assert_eq(sdr.discrete_state_name(2), Some("Management controller intentionally offline"))
  assert_eq(sdr.discrete_state_name(3), Some("Management controller unavailable due to an error"))
}

///|
test "management history reports only tagged affected sensor numbers" {
  for first in 0..<256 {
    let event = health_report(0x28, 4, 0x6f, Bytes::from_array([first.to_byte(), 0x42, 0xff]))
    assert_eq(event.sensor_number, 0x31)
    let expected = first >= 0xc0 && ((first & 15) == 0 || (first & 15) == 4)
    assert_eq(event.reported_affected_sensor_number(), if expected { Some(0x42) } else { None })
  }
  assert_eq(health_report(0x28, 4, 0x6f, b"\xc0\xff\x00").reported_affected_sensor_number(), None)
  assert_eq(health_report(0x28, 3, 0x6f, b"\xc4\x42\x00").reported_affected_sensor_number(), None)
  assert_eq(health_report(0x27, 4, 0x6f, b"\xc4\x42\x00").reported_affected_sensor_number(), None)
  assert_eq(health_report(0x28, 4, 0x08, b"\xc4\x42\x00").reported_affected_sensor_number(), None)
}

///|
test "management history keeps physical and malformed FRU extensions raw" {
  for second in 0..<256 {
    let data = Bytes::from_array([0xf5, second.to_byte(), 0xfe])
    let event = health_report(0x28, 4, 0x6f, data)
    let detail = event.reported_logical_fru_failure()
    assert_eq(detail is Some(_), (second & 0xe7) == 0x80)
    if detail is Some(record) {
      assert_eq(record.device_id, 0xfe)
      assert_eq(record.lun, ((second >> 3) & 3).to_byte())
    }
    assert_eq(event.event_data, data)
  }
  for data in [b"\xf5\x80\xff", b"\xe5\x80\x05", b"\xc5\x80\x05", b"\x35\x80\x05", b"\xf6\x80\x05"] {
    assert_eq(health_report(0x28, 4, 0x6f, data).reported_logical_fru_failure(), None)
  }
}
