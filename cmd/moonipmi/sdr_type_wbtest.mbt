///|
fn type_test_record(
  kind : Byte,
  sensor_type : Byte,
  number : Byte,
  name : Bytes,
  entity~ : Byte = 7,
  instance~ : Byte = 1,
) -> @ipmi.SdrRecord raise {
  let id_offset = match kind {
    1 => 42
    2 => 26
    3 => 11
    _ => fail("expected a sensor record")
  }
  let body : Array[Byte] = Array::make(id_offset, 0)
  body[0] = 0x20
  body[2] = number
  body[3] = entity
  body[4] = instance
  if kind == 3 {
    body[5] = sensor_type
    body[6] = 0x6f
  } else {
    body[7] = sensor_type
    if kind == 1 {
      body[8] = 1
      body[16] = 18 // RPM
      body[19] = 60 // raw reading to RPM
    } else {
      body[8] = 8 // generic device presence
      body[15] = 0xc0
    }
  }
  body.push((0xc0 + name.length()).to_byte())
  body.append(name.to_array())
  let wire : Array[Byte] = [number, 0, 0x51, kind, body.length().to_byte()]
  wire.append(body)
  @ipmi.decode_sdr_record(Bytes::from_array(wire))
}

///|
test "SDR type accepts a full name as one selector and defaults to the catalog" {
  let prefix = ["-E", "-Hfixture.invalid", "-Ufixture"]
  guard invocation(prefix + ["sdr", "type"]) is Read(_, SdrType(None)) else {
    fail("expected SDR type catalog")
  }
  guard invocation(prefix + ["-c", "sdr", "type", "Drive Slot / Bay"])
    is Read(options, SdrType(Some("Drive Slot / Bay"))) else {
    fail("expected SDR type selector")
  }
  assert_true(options.csv)
}

///|
async test "SDR type preserves mixed record order and reads only matching live sensors" {
  let records = [
    type_test_record(1, 4, 0x36, b"Rear Fan"),
    type_test_record(2, 13, 0x31, b"Disk Bay"),
    type_test_record(3, 4, 0x39, b"Fan Alarm"),
    type_test_record(2, 4, 0x32, b"Fan Module"),
    type_test_record(1, 4, 0x30, b"Front Fan"),
    type_test_record(3, 5, 0x3a, b"Door Alarm"),
  ]
  let reads = []
  let read_sensor = async fn(sensor : @ipmi.SdrSensor) {
    @async.pause()
    reads.push(sensor.number)
    let command = @ipmi.ReadCommand::GetSensorReading(sensor.number)
    let raw = match sensor.number {
      b'\x36' => b"\x81\x14\x6b\x20\x00\x2d\x00\x14\xc0\x00\x00\xdf"
      b'\x32' => b"\x81\x14\x6b\x20\x00\x2d\x00\x00\xc0\x02\x00\xf1"
      b'\x30' => b"\x81\x14\x6b\x20\x00\x2d\x00\x1e\xc0\x00\x00\xd5"
      _ => fail("unexpected sensor read")
    }
    command.decode(raw, 0).sensor_reading()
  }
  assert_eq(
    sdr_inventory_rows(records, Some(4), read_sensor, csv=false),
    "Rear Fan         | 36h | ok  |  7.1 | 1200 RPM\n" +
    "Fan Alarm        | 39h | ns  |  7.1 | Event-Only\n" +
    "Fan Module       | 32h | ok  |  7.1 | Device Present\n" +
    "Front Fan        | 30h | ok  |  7.1 | 1800 RPM\n",
  )
  assert_eq(reads, [b'\x36', b'\x32', b'\x30'])
  reads.clear()
  assert_eq(
    sdr_inventory_rows(records, Some(4), read_sensor, csv=true),
    "Rear Fan,1200,RPM,ok\nFan Alarm,39h,ns,7.1,Event-Only\n" +
    "Fan Module,32h,ok,7.1,Device Present\nFront Fan,1800,RPM,ok\n",
  )
  assert_eq(reads, [b'\x36', b'\x32', b'\x30'])
  reads.clear()
  assert_eq(sdr_inventory_rows(records, Some(2), read_sensor, csv=false), "")
  assert_eq(
    sdr_inventory_rows(records, Some(5), read_sensor, csv=true),
    "Door Alarm,3Ah,ns,7.1,Event-Only\n",
  )
  assert_true(reads.is_empty())
}
