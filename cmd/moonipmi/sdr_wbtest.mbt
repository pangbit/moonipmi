///|
fn compact_test_sensor(
  sensor_type~ : Byte,
  entity~ : Byte,
  readable~ : Int32,
) -> @ipmi.SdrSensor raise {
  // Sensor 31h, owner 20h, entity instance 2, sensor-specific discrete events.
  let body : Array[Byte] = Array::make(26, 0)
  body[0] = 0x20
  body[2] = 0x31
  body[3] = entity
  body[4] = 2
  body[7] = sensor_type
  body[8] = 0x6f
  body[13] = (readable & 0xff).to_byte()
  body[14] = (readable >> 8).to_byte()
  body[15] = 0xc0
  body.append(b"\xc3Bay".to_array())
  let wire : Array[Byte] = [1, 0, 0x51, 2, body.length().to_byte()]
  wire.append(body)
  let record = @ipmi.decode_sdr_record(Bytes::from_array(wire))
  guard record.sensor() is Some(sensor) else { fail("missing Compact sensor") }
  sensor
}

///|
fn compact_test_reading(
  command : @ipmi.ReadCommand,
  mask : Int32,
) -> @ipmi.SensorReading raise {
  let low = mask & 0xff
  let high = mask >> 8
  // Successful Get Sensor Reading, sequence zero, scanning enabled and raw value zero.
  let wire = b"\x81\x14\x6b\x20\x00\x2d\x00\x00\xc0".to_array()
  wire.append([low.to_byte(), high.to_byte(), (0xf3 - low - high).to_byte()])
  command.decode(Bytes::from_array(wire), 0).sensor_reading()
}

///|
test "Compact Entity Presence records render short, extended and CSV rows" {
  let sensor = compact_test_sensor(sensor_type=0x25, entity=7, readable=7)
  assert_eq(sensor.read_support(), None)
  assert_eq(sensor.discrete_state_name(3), None)
  assert_eq(sensor_event_text(sensor, b"\x08"), "0x8")
  let command = @ipmi.ReadCommand::GetSensorReading(sensor.number)
  assert_eq(command.encode(0), b"\x20\x10\xd0\x81\x00\x2d\x31\x21")
  for (mask, label) in [(0, ""), (1, "Present"), (2, "Absent"), (4, "Disabled")] {
    let reading = compact_test_reading(command, mask)
    let result : SensorResult = { sensor, reading, }
    assert_eq(
      sdr_list_text(result),
      "Bay              | 0x00              | ok\n",
    )
    assert_eq(
      sdr_extended_text(result),
      "Bay              | 31h | ok  |  7.2 | \{label}\n",
    )
    assert_eq(sdr_discrete_csv(result), "Bay,31h,ok,7.2,\{label}\n")
  }
}

///|
test "Compact Drive Slot rows cover standard states and preserve unknown bits" {
  let sensor = compact_test_sensor(sensor_type=0x0d, entity=26, readable=0x1ff)
  assert_eq(sensor.read_support(), None)
  let command = @ipmi.ReadCommand::GetSensorReading(sensor.number)
  assert_eq(command.encode(0), b"\x20\x10\xd0\x81\x00\x2d\x31\x21")
  let cases = [
    (0, ""),
    (3, "Drive Present, Drive Fault"),
    (5, "Drive Present, Predictive Failure"),
    (6, "Drive Fault, Predictive Failure"),
    (7, "Drive Present, Drive Fault, Predictive Failure"),
    (0xa1, "Drive Present, In Critical Array, Rebuild In Progress"),
    (0x101, "Drive Present, Rebuild Aborted"),
    (0x103, "Drive Present, Drive Fault, Rebuild Aborted"),
    (0x200, "0x200"),
    (0x201, "0x201"),
    (0x4100, "0x4100"),
  ]
  for
    offset, name in [
      "Drive Present", "Drive Fault", "Predictive Failure", "Hot Spare", "Parity Check In Progress",
      "In Critical Array", "In Failed Array", "Rebuild In Progress", "Rebuild Aborted",
    ] {
    assert_eq(sensor.discrete_state_name(offset), Some(name))
    cases.push((1 << offset, name))
  }
  for offset in 9..<15 {
    assert_eq(sensor.discrete_state_name(offset), None)
  }
  for (mask, events) in cases {
    let reading = compact_test_reading(command, mask)
    let result : SensorResult = { sensor, reading, }
    assert_eq(
      sdr_list_text(result),
      "Bay              | 0x00              | ok\n",
    )
    assert_eq(
      sdr_extended_text(result),
      "Bay              | 31h | ok  | 26.2 | \{events}\n",
    )
    assert_eq(sdr_discrete_csv(result), "Bay,31h,ok,26.2,\{events}\n")
  }
}

///|
test "Compact Processor retains the whole mask for unnamed offsets" {
  let sensor = compact_test_sensor(sensor_type=0x07, entity=3, readable=0x1fff)
  assert_eq(sensor_event_text(sensor, b"\x03\x00"), "IERR, Thermal Trip")
  assert_eq(sensor_event_text(sensor, b"\x00\x20"), "0x2000")
  assert_eq(sensor_event_text(sensor, b"\x01\x40"), "0x4001")
}

///|
test "Named analog lookup validates records after the requested sensor" {
  let record = type_test_record(1, 1, 0x42, b"Outlet Temp")
  let locator = asset_test_locator(10, b"Outlet Temp")
  assert_eq(
    sensor_reading_index([record, locator]).get("Outlet Temp"),
    Some(record),
  )
  assert_eq(
    sensor_reading_index([locator, record]).get("Outlet Temp"),
    Some(locator),
  )
  assert_eq(sensor_reading_index([locator]).get("Missing"), None)
  // Each header is complete. Its body still has to pass the relevant parser.
  for
    other in [
      @ipmi.decode_sdr_record(b"\x02\x00\x51\x11\x01\x20"),
      @ipmi.decode_sdr_record(b"\x02\x00\x51\x01\x01\x20"),
      asset_test_locator(11, b"\x80"),
    ] {
    let result = Ok(sensor_reading_index([record, other])) catch {
      error => Err(error)
    }
    guard result is Err(_) else {
      fail("accepted an invalid record following the target")
    }
  }
}

///|
test "Named lookups pass valid encoded IDs without using their display text" {
  let bcd = @ipmi.decode_sdr_record(
    b"\x01\x00\x51\x02\x1e" +
    b"\x20\x00\x31\x0a\x01\x63\x40\x25\x6f\x07\x00\x07\x00\x07\x00\xc0" +
    Bytes::make(10, 0) +
    b"\x45\x21\x0d\x03",
  )
  let packed = @ipmi.decode_sdr_record(
    b"\x02\x00\x51\x11\x0e\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00\x84\x29\xdc\xa6",
  )
  let latin = type_test_record(3, 8, 9, b"Caf\xe9")
  let empty = type_test_record(1, 1, 0x43, b"")
  let unnamed = @ipmi.decode_sdr_record(
    b"\x03\x00\x51\x01\x2b" + empty.data[:42].to_owned() + b"\x00",
  )
  let records = [bcd, packed, latin, unnamed, empty]
  let index = sensor_reading_index(records)
  for name in ["12:03", "IPMI", "Café", ""] {
    assert_eq(index.get(name), None)
    assert_eq(named_sdr_record(records, name), None)
  }
  let target = type_test_record(1, 1, 0x42, b"Outlet Temp")
  records.push(target)
  assert_eq(sensor_reading_index(records).get("Outlet Temp"), Some(target))
  assert_eq(named_sdr_get(records, "Outlet Temp"), Some((target, None)))
}

///|
test "Named lookups reject invalid packed lengths and Latin-1 controls" {
  let prefix = b"\x02\x00\x51\x11\x0d\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00"
  let target = type_test_record(1, 1, 0x42, b"Outlet Temp")
  for id in [b"\x84\x29\xdc", b"\x45\x21\x0d", b"\xc2A\x85"] {
    let invalid = @ipmi.decode_sdr_record(prefix + id)
    try named_sdr_record([invalid, target], "Outlet Temp") catch {
      CliError(_) => ()
      error => raise error
    } noraise {
      _ => fail("accepted an invalid identifier before the target")
    }
    try sensor_reading_index([target, invalid]) catch {
      CliError(_) => ()
      error => raise error
    } noraise {
      _ => fail("accepted an invalid identifier after the target")
    }
  }
}

///|
test "SDR get selects one exact name and preserves the first record" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  for (flags, csv) in [([], false), (["-c"], true)] {
    guard invocation(prefix + flags + ["sdr", "get", "Bay 1"])
      is Read(options, SdrGet(name)) else {
      fail("expected named SDR lookup")
    }
    assert_eq(name, "Bay 1")
    assert_eq(options.csv, csv)
  }
  for args in [["sdr", "get"], ["sdr", "get", ""], ["sdr", "get", "Bay", "1"]] {
    let result = Ok(invocation(prefix + args)) catch { error => Err(error) }
    guard result is Err(_) else { fail("expected a single nonempty name") }
  }
  let first = type_test_record(2, 0x25, 0x31, b"Bay 1")
  let second = type_test_record(2, 0x25, 0x32, b"Bay 1")
  for name in ["bay 1", "Bay", "Bay 10"] {
    assert_eq(named_sdr_record([first, second], name), None)
  }
  assert_eq(named_sdr_record([first, second], "Bay 1"), Some(first))
  assert_eq(named_sdr_record([second, first], "Bay 1"), Some(second))
  assert_eq(named_sdr_get([first, second], "Bay 1"), Some((first, None)))
  assert_eq(named_sdr_get([second, first], "Bay 1"), Some((second, None)))
}

///|
fn named_shared_compact_fixture(
  number : Byte,
  base : Bytes,
  offset : Byte,
  instance : Byte,
) -> @ipmi.SdrRecord raise {
  let stored = type_test_record(2, 0x0d, number, base, entity=4, instance~)
  let data = stored.data.to_array()
  data[18] = 0x12
  data[19] = 0x80 | offset
  let header = Bytes::from_array([number, 0, 0x51, 2, data.length().to_byte()])
  @ipmi.decode_sdr_record(header + Bytes::from_array(data))
}

///|
test "SDR get resolves a shared member and rejects the same name from another declaration" {
  let first = named_shared_compact_fixture(0x40, b"Bay ", 25, 7)
  let other = named_shared_compact_fixture(0x63, b"Bay A", 0, 20)
  let ordinary = type_test_record(2, 0x0d, 0x68, b"Bay AA", entity=4, instance=24)
  guard named_sdr_get([first], "Bay AA") is Some((source, Some(sensor))) else {
    fail("expected a shared member")
  }
  assert_eq(source, first)
  assert_eq((sensor.name, sensor.number, sensor.entity_instance), (Some("Bay AA"), 0x41, 8))
  assert_eq(named_sdr_get([first], "Bay "), None)
  for records in [[first, other], [other, first], [first, ordinary], [ordinary, first]] {
    try named_sdr_get(records, "Bay AA") catch {
      CliError(message) => assert_true(message.has_prefix("Ambiguous SDR name 'Bay AA'"))
      error => raise error
    } noraise {
      _ => fail("accepted a name with two source declarations")
    }
  }
}

///|
test "SDR get preserves a mixed known and unknown discrete state mask" {
  let record = type_test_record(2, 0x25, 0x31, b"Bay")
  let sensor = record.sensor().unwrap()
  let reading = compact_test_reading(@ipmi.GetSensorReading(sensor.number), 0x9)
  assert_eq(
    sdr_get_text(record, sensor, reading, csv=true),
    "Bay,31h,ok,7.1,0x9\n",
  )
}
