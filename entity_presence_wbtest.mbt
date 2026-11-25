///|
fn presence_sensor(sensor_type : Byte, event_type : Byte) -> SdrSensor raise {
  let data : Array[Byte] = Array::make(29, 0)
  data[0] = 0x20
  data[2] = 0x31
  data[3] = 0x0a
  data[4] = 1
  data[7] = sensor_type
  data[8] = event_type
  data[26] = 0xc2
  data[27] = 0x50
  data[28] = 0x53
  let record = decode_sdr_record(
    b"\x01\x00\x51\x02\x1d" + Bytes::from_array(data),
  )
  guard record.sensor() is Some(sensor) else {
    fail("missing synthetic sensor")
  }
  sensor
}

///|
fn presence_reading(
  flags : Byte,
  bits : Bytes,
) -> SensorReading raise ProtocolError {
  let response : Response = {
    completion_code: 0,
    data: Bytes::from_array([0, flags]) + bits,
  }
  response.sensor_reading()
}

///|
test "captured presence layouts use opposite present and absent bits" {
  let specific = presence_sensor(0x25, 0x6f)
  let generic = presence_sensor(8, 8)
  let first = presence_reading(0xc0, b"\x01")
  let second = presence_reading(0xc0, b"\x02\x00")
  assert_eq(specific.entity_presence(first), Some(Present))
  assert_eq(specific.entity_presence(second), Some(Absent))
  assert_eq(generic.entity_presence(first), Some(Absent))
  assert_eq(generic.entity_presence(second), Some(Present))
  let disabled = presence_reading(0xc0, b"\x04")
  assert_eq(specific.entity_presence(disabled), Some(EntityDisabled))
  assert_eq(generic.entity_presence(disabled), Some(UnrecognizedMask(4)))
}

///|
test "captured presence never treats unusable flags or empty masks as absence" {
  let sensor = presence_sensor(0x25, 0x6f)
  assert_eq(
    sensor.entity_presence(presence_reading(0x60, b"\x02")),
    Some(ReadingUnavailable),
  )
  assert_eq(
    sensor.entity_presence(presence_reading(0x80, b"\x02")),
    Some(ScanningDisabled),
  )
  assert_eq(
    sensor.entity_presence(presence_reading(0x40, b"\x01")),
    Some(Present),
  )
  assert_eq(sensor.entity_presence(presence_reading(0xc0, b"")), Some(NoStatus))
  assert_eq(
    sensor.entity_presence(presence_reading(0xc0, b"\x00")),
    Some(NoAssertedState),
  )
  assert_eq(
    sensor.entity_presence(presence_reading(0xc0, b"\x03")),
    Some(ConflictingStates(3)),
  )
  assert_eq(
    sensor.entity_presence(presence_reading(0xc0, b"\x05")),
    Some(ConflictingStates(5)),
  )
  assert_eq(
    sensor.entity_presence(presence_reading(0xc0, b"\x02\x01")),
    Some(UnrecognizedMask(258)),
  )
}

///|
test "captured presence is not inferred from other discrete or threshold sensors" {
  let s = presence_reading(0xc0, b"\x01")
  assert_eq(presence_sensor(0x25, 9).entity_presence(s), None)
  assert_eq(presence_sensor(0x08, 0x6f).entity_presence(s), None)
  assert_eq(presence_sensor(0x25, 1).entity_presence(s), None)
}
