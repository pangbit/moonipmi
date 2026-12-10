///|
async test "SDR elist all exports mixed records in wire order and reads only live sensors" {
  let records = [
    @ipmi.decode_sdr_record(
      b"\x08\x00\x51\x10\x15\x20\xa4\x00\x00\x00\x0a\x00\x07\x83\x09\xcaSPD EEPROM",
    ),
    type_test_record(1, 4, 0x36, b"Rear Fan"),
    @ipmi.decode_sdr_record(
      b"\x0e\x00\x51\x11\x18\x20\x0a\x80\x00\x00\x10\x00\x0a\x82\x00\xcdPSU Inventory",
    ),
    @ipmi.decode_sdr_record(
      b"\x06\x00\x51\x08\x0b\x07\x01\x00\x0a\x02\x00\x00\x00\x00\x00\x00",
    ),
    type_test_record(3, 4, 0x39, b"Fan Alarm"),
    @ipmi.decode_sdr_record(
      b"\x16\x00\x51\x12\x17\x20\x00\x20\x00\x00\x00\x00\x07\x01\x00\xccBaseboard MC",
    ),
    @ipmi.decode_sdr_record(
      b"\x13\x00\x51\x11\x19\x20\xaa\x00\x00\x00\x0a\x00\x07\x03\x00\xceCarrier EEPROM",
    ),
    type_test_record(2, 4, 0x32, b"Fan Module"),
    @ipmi.decode_sdr_record(
      b"\x1e\x00\x51\x12\x17\x2c\x00\x40\x00\x00\x00\x00\x07\x04\x00\xccExpansion MC",
    ),
  ]
  let reads = []
  let read_sensor = async fn(sensor : @ipmi.SdrSensor) {
    @async.pause()
    reads.push(sensor.number)
    let raw = match sensor.number {
      b'\x36' => b"\x81\x14\x6b\x20\x00\x2d\x00\x14\xc0\x00\x00\xdf"
      b'\x32' => b"\x81\x14\x6b\x20\x00\x2d\x00\x00\xc0\x02\x00\xf1"
      _ => fail("unexpected sensor read")
    }
    @ipmi.ReadCommand::GetSensorReading(sensor.number).decode(raw, 0)
  }
  assert_eq(
    sdr_inventory_rows(records, None, read_sensor, csv=false),
    "SPD EEPROM       | 00h | ns  |  7.3 | Generic Device @20h:A4h.9\n" +
    "Rear Fan         | 36h | ok  |  7.1 | 1200 RPM\n" +
    "PSU Inventory    | 00h | ns  | 10.2 | Logical FRU @0Ah\n" +
    "Fan Alarm        | 39h | ns  |  7.1 | Event-Only\n" +
    "Baseboard MC     | 00h | ok  |  7.1 | Static MC @ 20h\n" +
    "Carrier EEPROM   | 00h | ns  |  7.3 | Physical FRU @AAh\n" +
    "Fan Module       | 32h | ok  |  7.1 | Device Present\n" +
    "Expansion MC     | 00h | ok  |  7.4 | Dynamic MC @ 2Ch\n",
  )
  assert_eq(reads, [b'\x36', b'\x32'])
  reads.clear()
  assert_eq(
    sdr_inventory_rows(records, None, read_sensor, csv=true),
    "SPD EEPROM,00h,ns,7.3\nRear Fan,1200,RPM,ok\n" +
    "PSU Inventory,00h,ns,10.2\nFan Alarm,39h,ns,7.1,Event-Only\n" +
    "Baseboard MC,00h,ok,7.1\nCarrier EEPROM,00h,ns,7.3\n" +
    "Fan Module,32h,ok,7.1,Device Present\nExpansion MC,00h,ok,7.4\n",
  )
  assert_eq(reads, [b'\x36', b'\x32'])
  reads.clear()
  for csv in [false, true] {
    assert_eq(sdr_inventory_rows([], None, read_sensor, csv~), "")
  }
  assert_true(reads.is_empty())
}

///|
async test "SDR inventory names Full non-analog discrete states and retains unknown masks" {
  let cases : Array[(Byte, Byte, Byte, Bytes, Int32, Byte, Byte)] = [
    (0x25, 10, 1, b"PSU Present", 7, 0xc0, 1),
    (0x25, 10, 2, b"PSU Absent", 7, 0xc0, 2),
    (0x25, 10, 3, b"PSU Disabled", 7, 0xc0, 4),
    (0x0d, 26, 2, b"Bay Status", 0x1ff, 0xc0, 7),
    (0x07, 3, 2, b"CPU Status", 0x1fff, 0xc0, 3),
    (0x25, 10, 4, b"PSU Ambiguous", 7, 0xc0, 9),
    (0x25, 10, 5, b"PSU Unreadable", 7, 0xe0, 2),
    (0x25, 10, 6, b"PSU No State", 7, 0xc0, 0),
  ]
  let records = cases.mapi((i, entry) => {
    let (kind, entity, instance, name, supported, _, _) = entry
    let number = (0x31 + i).to_byte()
    let record = type_test_record(1, kind, number, name, entity~, instance~)
    let raw = record.captured_bytes().to_array()
    raw[0] = (i + 1).to_byte()
    raw[13] = 0x6f
    for offset in [14, 16, 18] {
      raw[offset] = supported.to_byte()
      raw[offset + 1] = (supported >> 8).to_byte()
    }
    raw[20] = 0xc0
    raw[21] = 0
    raw[24] = 0
    @ipmi.decode_sdr_record(Bytes::from_array(raw))
  })
  let reads : Array[Byte] = []
  let read_sensor = async fn(sensor : @ipmi.SdrSensor) {
    @async.pause()
    let (_, _, _, _, _, flags, state) = cases[sensor.number.to_int() - 0x31]
    reads.push(sensor.number)
    let checksum = (0x1b3 - flags.to_int() - state.to_int()).to_byte()
    let raw = b"\x81\x14\x6b\x20\x00\x2d\x00\x00" +
      Bytes::from_array([flags, state, 0, checksum])
    @ipmi.ReadCommand::GetSensorReading(sensor.number).decode(raw, 0)
  }
  assert_eq(
    sdr_inventory_rows(records, None, read_sensor, csv=false),
    "PSU Present      | 31h | ok  | 10.1 | Present\n" +
    "PSU Absent       | 32h | ok  | 10.2 | Absent\n" +
    "PSU Disabled     | 33h | ok  | 10.3 | Disabled\n" +
    "Bay Status       | 34h | ok  | 26.2 | Drive Present, Drive Fault, Predictive Failure\n" +
    "CPU Status       | 35h | ok  |  3.2 | IERR, Thermal Trip\n" +
    "PSU Ambiguous    | 36h | ok  | 10.4 | 0x9\n" +
    "PSU Unreadable   | 37h | ns  | 10.5 | No Reading\n" +
    "PSU No State     | 38h | ok  | 10.6 | \n",
  )
  let expected_reads = b"\x31\x32\x33\x34\x35\x36\x37\x38".to_array()
  assert_eq(reads, expected_reads)
  reads.clear()
  assert_eq(
    sdr_inventory_rows(records, None, read_sensor, csv=true),
    "PSU Present,31h,ok,10.1,Present\nPSU Absent,32h,ok,10.2,Absent\n" +
    "PSU Disabled,33h,ok,10.3,Disabled\n" +
    "Bay Status,34h,ok,26.2,Drive Present, Drive Fault, Predictive Failure\n" +
    "CPU Status,35h,ok,3.2,IERR, Thermal Trip\nPSU Ambiguous,36h,ok,10.4,0x9\n" +
    "PSU Unreadable,37h,ns,10.5,No Reading\nPSU No State,38h,ok,10.6,\n",
  )
  assert_eq(reads, expected_reads)
  guard records[0].sensor() is Some(sensor) else {
    fail("expected a Full sensor")
  }
  let reading = read_sensor(sensor).sensor_reading()
  assert_eq(
    sdr_list_row(sensor, Some(reading), csv=false, extended=false),
    "PSU Present      | 0x00              | ok\n",
  )
}

///|
async test "SDR inventory reads shared local Compact members in order and keeps readable members" {
  let record = @ipmi.decode_sdr_record(
    b"\x01\x00\x51\x02\x1f\x20\x00\x31\x0a\x01\x63\x40\x25\x6f" +
    b"\x07\x00\x07\x00\x07\x00\xc0\x00\x00\x03\x85" +
    Bytes::make(6, 0) + b"\xc4PSU ",
  )
  let reads = []
  let read_sensor = async fn(sensor : @ipmi.SdrSensor) {
    @async.pause()
    reads.push(sensor.number.to_int())
    let reply = match sensor.number {
      b'\x31' => b"\x81\x14\x6b\x20\x00\x2d\x00\x00\xc0\x01\x00\xf2"
      b'\x32' => b"\x81\x14\x6b\x20\x00\x2d\xcb\xe8"
      b'\x33' => b"\x81\x14\x6b\x20\x00\x2d\x00\x00\xc0\x02\x00\xf1"
      _ => fail("unexpected sensor read")
    }
    @ipmi.ReadCommand::GetSensorReading(sensor.number).decode(reply, 0)
  }
  assert_eq(
    sdr_inventory_rows([record], None, read_sensor, csv=true),
    "PSU 5,31h,ok,10.1,Present\nPSU 6,32h,ns,10.2,No Reading\nPSU 7,33h,ok,10.3,Absent\n",
  )
  assert_eq(reads, [0x31, 0x32, 0x33])
  reads.clear()
  assert_eq(
    sdr_inventory_rows(
      [record], None, read_sensor, csv=true, entity=Some({ id: 10, instance: 3, }),
    ),
    "PSU 7,33h,ok,10.3,Absent\n",
  )
  assert_eq(reads, [0x33])
}

///|
test "SDR elist fru preserves locator aliases and emits only FRU metadata" {
  let first = @ipmi.decode_sdr_record(
    b"\x01\x00\x51\x11\x15\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00\xcaBay module",
  )
  let second = @ipmi.decode_sdr_record(
    b"\x04\x00\x51\x11\x15\x20\x0b\x80\x00\x00\x10\x00\x0a\x02\x00\xcaBay module",
  )
  let left_alias = @ipmi.decode_sdr_record(
    b"\x06\x00\x51\x11\x15\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00\xcaShelf left",
  )
  let sensor = type_test_record(2, 4, 0x36, b"Rear fan")
  let other = @ipmi.decode_sdr_record(
    b"\x03\x00\x51\x10\x15\x20\xa4\x00\x00\x00\x0a\x00\x07\x01\x00\xcaSPD EEPROM",
  )
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  for
    (flags, expected) in [
      (
        [],
        "Bay module       | 00h | ns  | 10.1 | Logical FRU @0Ah\n" +
        "Bay module       | 00h | ns  | 10.2 | Logical FRU @0Bh\n" +
        "Shelf left       | 00h | ns  | 10.1 | Logical FRU @0Ah\n",
      ),
      (
        ["-c"],
        "Bay module,00h,ns,10.1\nBay module,00h,ns,10.2\nShelf left,00h,ns,10.1\n",
      ),
    ] {
    guard invocation(prefix + flags + ["sdr", "elist", "fru"])
      is Read(options, SdrMetadataList(filter)) else {
      fail("expected FRU locator metadata")
    }
    assert_eq(
      sdr_metadata_rows(
        [first, sensor, other, second, left_alias],
        filter,
        csv=options.csv,
      ),
      expected,
    )
    assert_eq(sdr_metadata_rows([sensor, other], filter, csv=options.csv), "")
  }
}

///|
async test "SDR entity follows local ID and instance before reading sensors" {
  let records = [
    @ipmi.decode_sdr_record(
      b"\x01\x00\x51\x11\x15\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00\xcaBay module",
    ),
    type_test_record(1, 4, 0x30, b"Other fan", entity=7, instance=2),
    type_test_record(1, 4, 0x36, b"Bay fan", entity=10, instance=0x82),
    @ipmi.decode_sdr_record(
      b"\x03\x00\x51\x11\x15\x20\x0b\x80\x00\x00\x10\x00\x0a\x02\x00\xcaBay module",
    ),
    type_test_record(3, 4, 0x39, b"Bay alarm", entity=10, instance=2),
    @ipmi.decode_sdr_record(
      b"\x06\x00\x51\x11\x16\x20\x0b\x80\x00\x00\x10\x00\x0a\x82\x00\xcbShelf right",
    ),
  ]
  let reads = []
  let read_sensor = async fn(sensor : @ipmi.SdrSensor) {
    @async.pause()
    reads.push(sensor.number)
    @ipmi.ReadCommand::GetSensorReading(sensor.number)
    .decode(b"\x81\x14\x6b\x20\x00\x2d\x00\x14\xc0\x00\x00\xdf", 0)
  }
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  let matched = "Bay fan,1200,RPM,ok\nBay module,00h,ns,10.2\nBay alarm,39h,ns,10.2,Event-Only\nShelf right,00h,ns,10.2\n"
  let text = "Bay fan          | 36h | ok  | 10.2 | 1200 RPM\n" +
    "Bay module       | 00h | ns  | 10.2 | Logical FRU @0Bh\n" +
    "Bay alarm        | 39h | ns  | 10.2 | Event-Only\n" +
    "Shelf right      | 00h | ns  | 10.2 | Logical FRU @0Bh\n"
  let all_slots = "Bay module,00h,ns,10.1\n" + matched
  for
    (selector, use_csv, expected, numbers) in [
      ("10.2", false, text, [b'\x36']),
      ("10.2", true, matched, [b'\x36']),
      ("010.002", true, matched, [b'\x36']),
      ("10", true, all_slots, [b'\x36']),
      ("10.127", true, all_slots, [b'\x36']),
      ("10.1", true, "Bay module,00h,ns,10.1\n", []),
      ("11.2", true, "", []),
    ] {
    let flags = if use_csv { ["-c"] } else { [] }
    guard invocation(prefix + flags + ["sdr", "entity", selector])
      is Read(options, SdrEntity(filter)) else {
      fail("expected entity inventory")
    }
    assert_eq(
      sdr_inventory_rows(
        records,
        None,
        read_sensor,
        csv=options.csv,
        entity=Some(filter),
      ),
      expected,
    )
    assert_eq(reads, numbers)
    reads.clear()
  }
}

///|
test "SDR entity rejects invalid selectors before session setup" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture", "sdr", "entity"]
  for
    args in [
      [],
      ["10", "20"],
      [""],
      ["-1"],
      ["256"],
      ["10.128"],
      ["10.-1"],
      ["10."],
      [".1"],
      ["10.1.2"],
      ["0x0a"],
      ["10.1 "],
      ["１０.１"],
      ["9999999999999999999"],
    ] {
    let rejected = try {
      ignore(invocation(prefix + args))
      false
    } catch {
      CliError(_) => true
      other => raise other
    }
    assert_true(rejected)
  }
}
