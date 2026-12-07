///|
fn health_report(
  sensor : Byte,
  rev : Byte,
  typ : Byte,
  data : Bytes,
  generator~ : Int32 = 0x20,
) -> SelEvent raise {
  let head = b"\x10\x00\x02\x00\x00\x00\x20" +
    Bytes::from_array([generator.to_byte(), (generator >> 8).to_byte()])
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
test "management history distinguishes logical FRU IDs from physical addresses" {
  for second in 0..<256 {
    let data = Bytes::from_array([0xf5, second.to_byte(), 0xa4])
    let event = health_report(0x28, 4, 0x6f, data)
    let lun = ((second >> 3) & 3).to_byte()
    assert_eq(event.reported_logical_fru_failure(), if (second & 0xe7) == 0x80 {
      Some({ device_id: 0xa4, lun })
    } else {
      None
    })
    assert_eq(event.reported_physical_fru_failure(), if (second & 0xe0) == 0 {
      Some({ address_7bit: 0x52, lun, private_bus_id: (second & 7).to_byte() })
    } else {
      None
    })
    assert_eq(event.event_data, data)
  }
  for data in [b"\xf5\x80\xff", b"\xe5\x80\x05", b"\xc5\x80\x05", b"\x35\x80\x05", b"\xf6\x80\x05"] {
    assert_eq(health_report(0x28, 4, 0x6f, data).reported_logical_fru_failure(), None)
  }
  for data in [b"\xf5\x00\xa5", b"\xe5\x00\xa4", b"\xc5\x00\xa4", b"\x35\x00\xa4", b"\xf6\x00\xa4"] {
    let event = health_report(0x28, 4, 0x6f, data)
    assert_eq(event.reported_physical_fru_failure(), None)
    assert_eq(event.event_data, data)
  }
}

///|
test "historical FRU failure needs a recorded IPMB generator" {
  let target = SelLogicalFruFailure::{ device_id: 0x0a, lun: 1 }
  let cases : Array[(Int32, Byte, SelGeneratorSource?, SelLogicalFruFailure?)] = [
    (
      0x1222,
      4,
      Some(IpmbGenerator(address_7bit=0x11, channel=1, lun=2)),
      Some(target),
    ),
    (0x0023, 4, Some(SoftwareGenerator(id=0x11, channel=0)), None),
    (0x1422, 4, None, None),
    (0x0020, 3, None, None),
    (0x0123, 4, None, None),
    (
      0x0020,
      4,
      Some(IpmbGenerator(address_7bit=0x10, channel=0, lun=0)),
      Some(target),
    ),
  ]
  for entry in cases {
    let (generator, revision, expected_source, expected_fru) = entry
    let data = b"\xf5\x88\x0a"
    let event = health_report(0x28, revision, 0x6f, data, generator~)
    assert_eq(event.generator_source(), expected_source)
    assert_eq(event.reported_logical_fru_failure(), expected_fru)
    assert_eq(event.generator_id, generator)
    assert_eq(event.event_data, data)
    let physical_data = b"\xf5\x1d\xa6"
    let physical = health_report(0x28, revision, 0x6f, physical_data, generator~)
    assert_eq(physical.reported_physical_fru_failure(), if expected_fru is Some(_) {
      Some({ address_7bit: 0x53, lun: 3, private_bus_id: 5 })
    } else {
      None
    })
    assert_eq(physical.reported_logical_fru_failure(), None)
    assert_eq(physical.event_data, physical_data)
  }
}
