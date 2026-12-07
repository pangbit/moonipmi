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
