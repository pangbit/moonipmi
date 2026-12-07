///|
test "stored Compact sharing preserves the fields independently" {
  // Fixed Compact discrete sensor fields up to the two sharing bytes.
  let before = b"\x01\x00\x51\x02\x1e\x20\x00\x31\x0a\x01\x63\x40\x25\x6f\x07\x00\x07\x00\x07\x00\xc0\x00\x00"
  let after = Bytes::make(6, 0) + b"\xc3PSU"
  for (fields, count, code, label, offset, increments) in [
    (b"\x43\x05", 3, b'\x00', Some("numeric"), 5, false),
    (b"\x93\x9a", 3, b'\x01', Some("alpha"), 26, true),
    (b"\x00\x00", 0, b'\x00', Some("numeric"), 0, false),
    (b"\x22\x00", 2, b'\x02', None, 0, false),
    (b"\x32\x00", 2, b'\x03', None, 0, false),
  ] {
    let record = decode_sdr_record(before + fields + after)
    let sharing = record.stored_compact_sharing().unwrap()
    assert_eq(sharing.share_count, count)
    assert_eq(sharing.modifier_type_raw, code)
    assert_eq(sharing.modifier_label(), label)
    assert_eq(sharing.modifier_offset, offset)
    assert_eq(sharing.entity_instance_increments, increments)
  }
  let full = decode_sdr_record(saved_reading_record())
  assert_eq(full.stored_compact_sharing(), None)
}

///|
fn compact_sharing_fixture(
  number : Byte,
  sharing : Byte,
  modifier : Byte,
  instance : Byte,
  owner~ : Byte = 0x20,
) -> SdrRecord raise {
  let record = saved_reading_record(
    compact=true,
    owner~,
    sensor_number=number,
    sharing~,
    event_type=0x6f,
    units_raw=0xc0,
  ).to_array()
  record[4] = 31
  record[8] = 10
  record[9] = instance
  record[12] = 0x25
  record[24] = modifier
  record[31] = 0xc4
  record.append(b"PSU ".to_array())
  decode_sdr_record(Bytes::from_array(record))
}

///|
test "Compact instances use declared suffixes and preserve addressing" {
  for (sharing, modifier, expected_names, expected_entities) in [
    (b'\x03', b'\x05', ["PSU 5", "PSU 6", "PSU 7"], [2, 2, 2]),
    (b'\x13', b'\x99', ["PSU Z", "PSU AA", "PSU AB"], [2, 3, 4]),
  ] {
    let record = compact_sharing_fixture(0x31, sharing, modifier, 0x82)
    let sensors = record.sensor_instances()
    assert_eq(sensors.map(sensor => sensor.name.unwrap()), expected_names)
    assert_eq(sensors.map(sensor => sensor.number.to_int()), [0x31, 0x32, 0x33])
    assert_eq(sensors.map(sensor => sensor.entity_instance), expected_entities)
    for sensor in sensors {
      assert_eq((sensor.owner_id, sensor.owner_channel, sensor.owner_lun), (0x20, 0, 0))
      assert_true(sensor.logical_entity)
      assert_eq(sensor.raw_name, b"PSU ")
      assert_eq(sensor.read_support(), None)
    }
    assert_eq(record.sensor().unwrap().name, Some("PSU "))
    assert_eq(record.stored_compact_sharing().unwrap().share_count, 3)
  }
  let remote = compact_sharing_fixture(0x31, 0x03, 0, 2, owner=0x22)
  for sensor in remote.sensor_instances() {
    assert_eq(sensor.owner_id, 0x22)
    assert_true(sensor.read_support() is Some(_))
  }
}

///|
test "Compact instances keep singleton names and reject out-of-range groups" {
  for sharing in [b'\x10', b'\x11'] {
    let record = compact_sharing_fixture(0xfe, sharing, 0xff, 0xff)
    assert_eq(record.sensor_instances(), [record.sensor().unwrap()])
  }
  let boundary = compact_sharing_fixture(0xfc, 0x13, 0xff, 0xfd)
  let last = boundary.sensor_instances()[2]
  assert_eq((last.name, last.number.to_int(), last.entity_instance), (Some("PSU DZ"), 0xfe, 0x7f))
  assert_true(last.logical_entity)
  for (number, sharing, modifier, instance) in [
    (b'\xfd', b'\x03', b'\x01', b'\x01'),
    (b'\xff', b'\x01', b'\x01', b'\x01'),
    (b'\x31', b'\x03', b'\x80', b'\xfe'),
    (b'\x31', b'\x23', b'\x01', b'\x01'),
  ] {
    let record = compact_sharing_fixture(number, sharing, modifier, instance)
    rejected(() => ignore(record.sensor_instances()))
  }
}
