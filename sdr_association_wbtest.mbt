///|
fn stored_association(body : Bytes, kind~ : Byte = 0x08) -> SdrEntityAssociation? raise ProtocolError {
  let header = Bytes::from_array([1, 0, 0x51, kind, body.length().to_byte()])
  decode_sdr_record(header + body).system_entity_association()
}

///|
test "system entity association preserves logical, link and policy metadata" {
  guard stored_association(b"\x25\x81\x60\x0a\x01\x08\x1a\x00\x00\x00\x00")
    is Some(association) else {
    fail("expected system-relative association")
  }
  assert_eq((association.container_id, association.container_instance), (0x25, 0x81))
  assert_true(association.linked && association.presence_sensor_required)
  assert_eq(association.members, [
    { entity_id: 0x0a, first_instance: 1, last_instance: None },
    { entity_id: 8, first_instance: 0x1a, last_instance: None },
  ])
}

///|
test "system entity association keeps ranges without expanding membership" {
  guard stored_association(b"\x13\x01\x80\x0a\x07\x0a\x08\x1d\x00\x1d\x00")
    is Some(association) else {
    fail("expected stored ranges")
  }
  assert_eq(association.members, [
    { entity_id: 10, first_instance: 7, last_instance: Some(8) },
    { entity_id: 29, first_instance: 0, last_instance: Some(0) },
  ])
  assert_false(association.linked || association.presence_sensor_required)
  guard stored_association(b"\x13\x00\x80\x0a\x81\x0a\x82\x00\x00\x00\x00")
    is Some(single) else {
    fail("expected one range")
  }
  assert_eq(single.members, [
    { entity_id: 10, first_instance: 0x81, last_instance: Some(0x82) },
  ])
}

///|
test "system entity association rejects malformed and device-relative fields" {
  for
    body in [
      b"\x25",
      b"\x25\x60\x00\x0a\x01\x00\x00\x00\x00\x00\x00",
      b"\x25\x01\x00\x0a\x60\x00\x00\x00\x00\x00\x00",
      b"\x25\x01\x00\x0a\x01\x00\x01\x00\x00\x00\x00",
      b"\x25\x01\x80\x0a\x01\x0b\x02\x00\x00\x00\x00",
      b"\x25\x01\x80\x0a\x02\x0a\x01\x00\x00\x00\x00",
      b"\x25\x01\x80\x0a\x01\x0a\x82\x00\x00\x00\x00",
      b"\x25\x01\x80\x0a\x01\x0a\x02\x00\x00\x0a\x03",
    ] {
    let result = Ok(stored_association(body)) catch { e => Err(e) }
    guard result is Err(_) else { fail("invalid association was decoded") }
  }
  assert_eq(stored_association(b"", kind=0x09), None)
}
