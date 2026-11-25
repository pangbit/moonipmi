///|
fn synthetic_event_only(body : Bytes) -> SdrEventOnlySensor? raise ProtocolError {
  let header = Bytes::from_array([1, 0, 0x51, 0x03, body.length().to_byte()])
  decode_sdr_record(header + body).event_only_sensor()
}

///|
test "Event-Only record separates IPMB owner, sensor LUN and FRU LUN" {
  guard synthetic_event_only(
      b"\x20\x3e\x31\x0a\x81\x25\x6f\x53\x86\x00\xbc\xc5Event",
    ) is Some(sensor) else {
    fail("expected stored Event-Only metadata")
  }
  assert_eq(sensor.owner, IpmbAddress(0x10))
  assert_eq((sensor.owner_byte, sensor.channel_lun_byte), (0x20, 0x3e))
  assert_eq((sensor.channel(), sensor.sensor_lun(), sensor.fru_owner_lun()), (3, 2, 3))
  assert_eq((sensor.number, sensor.entity_id, sensor.entity_instance), (0x31, 10, 0x81))
  assert_eq((sensor.sensor_type, sensor.event_type), (0x25, 0x6f))
  assert_eq((sensor.share_and_direction, sensor.share_modifier), (0x53, 0x86))
  assert_eq(sensor.share_count_field(), 3)
  assert_eq((sensor.oem, sensor.id_type_length), (0xbc, 0xc5))
  assert_eq((sensor.raw_name, sensor.name), (b"Event", Some("Event")))
}

///|
test "Event-Only software owner and unsupported stored name are preserved" {
  guard synthetic_event_only(
      b"\x6b\x00\xfe\x07\x02\x07\x6f\x00\x00\x00\x00\xc2\x80\xff",
    ) is Some(sensor) else {
    fail("expected a software-owned Event-Only record")
  }
  assert_eq(sensor.owner, SoftwareId(0x35))
  assert_eq(sensor.share_count_field(), 0)
  assert_eq((sensor.raw_name, sensor.name), (b"\x80\xff", None))
}

///|
test "Event-Only record rejects reserved numbers or malformed lengths" {
  for
    data in [
      b"\x20",
      b"\x20\x00\xff\x0a\x01\x25\x6f\x00\x00\x00\x00\x00",
      b"\x20\x00\x31\x0a\x01\x25\x6f\x00\x00\x00\x00\xc4BAD",
    ] {
    let result = Ok(synthetic_event_only(data)) catch { e => Err(e) }
    guard result is Err(_) else { fail("expected invalid Event-Only record") }
  }
  assert_eq(decode_sdr_record(b"\x01\x00\x51\x01\x00").event_only_sensor(), None)
}
