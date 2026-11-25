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

///|
fn stored_device_association(body : Bytes) -> SdrAddressedEntityAssociation? raise ProtocolError {
  let header = Bytes::from_array([1, 0, 0x51, 9, body.length().to_byte()])
  decode_sdr_record(header + body).addressed_entity_association()
}

///|
test "device-relative association keeps equal instance numbers in distinct recorded scopes" {
  let prefix = b"\x25\x81\x20\x00\x60"
  let first = b"\x73\x1f\x0a\x61"
  let second = b"\x74\x20\x0a\x61"
  let unused = b"\x00\x00\x00\x00"
  let tail = b"\x01\x02\x03\x04\x05\x06"
  guard stored_device_association(prefix + first + second + unused + unused + tail)
    is Some(association) else {
    fail("expected stored addressed association")
  }
  assert_eq(association.container, { entity_id: 37, instance: 0x81, address_byte: 0x20, channel_byte: 0 })
  assert_true(association.linked && association.presence_sensor_required)
  assert_eq(association.reserved_tail, tail)
  assert_eq(association.members, [
    {
      first: { entity_id: 10, instance: 0x61, address_byte: 0x73, channel_byte: 0x1f },
      last: None,
    },
    {
      first: { entity_id: 10, instance: 0x61, address_byte: 0x74, channel_byte: 0x20 },
      last: None,
    },
  ])
}

///|
test "device-relative association keeps each endpoint and ambiguous recorded zeroes" {
  let prefix = b"\x13\x01\x24\x10\x80"
  let first = b"\x00\x00\x0a\x64"
  let last = b"\x74\x30\x0a\x66"
  let unused = Bytes::from_array(Array::make(14, 0))
  guard stored_device_association(prefix + first + last + unused) is Some(association) else {
    fail("expected a stored address-qualified range")
  }
  assert_eq(association.members, [
    {
      first: { entity_id: 10, instance: 0x64, address_byte: 0, channel_byte: 0 },
      last: Some({ entity_id: 10, instance: 0x66, address_byte: 0x74, channel_byte: 0x30 }),
    },
  ])
}

///|
test "device-relative association rejects wrong framing and half-empty ranges" {
  let prefix = b"\x13\x01\x24\x10\x80"
  let first = b"\x00\x00\x0a\x64"
  let last = b"\x74\x30\x0a\x66"
  let unused = Bytes::from_array(Array::make(14, 0))
  for body in [
    prefix,
    b"\x00\x01\x24\x10\x80" + first + last + unused,
    prefix + first + b"\x74\x30\x0b\x66" + unused,
    prefix + first + b"\x00\x00\x00\x00" + unused,
    prefix + first + b"\x74\x30\x00\x66" + unused,
  ] {
    let result = Ok(stored_device_association(body)) catch { e => Err(e) }
    guard result is Err(_) else { fail("invalid addressed association accepted") }
  }
  assert_eq(decode_sdr_record(b"\x01\x00\x51\x08\x00").addressed_entity_association(), None)
}
