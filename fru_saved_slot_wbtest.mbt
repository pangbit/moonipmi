///|
fn saved_slot_sensor(
  record_id~ : Byte = 2,
  owner~ : Byte = 0x20,
  channel_lun~ : Byte = 0,
  number~ : Byte = 0x31,
  entity~ : Byte = 1,
  sensor_type~ : Byte = 0x25,
  event_type~ : Byte = 0x6f,
  sharing~ : Byte = 0,
  modifier~ : Byte = 0,
  id_field~ : Bytes = b"\xc2PS",
) -> Bytes {
  let body : Array[Byte] = Array::make(26, 0)
  body[0] = owner
  body[1] = channel_lun
  body[2] = number
  body[3] = 0x0a
  body[4] = entity
  body[7] = sensor_type
  body[8] = event_type
  body[18] = sharing
  body[19] = modifier
  let data = Bytes::from_array(body) + id_field
  Bytes::from_array([record_id, 0, 0x51, 2, data.length().to_byte()]) + data
}

///|
fn saved_slot_locator(
  record_id~ : Byte = 1,
  id~ : Byte = 10,
  access~ : Byte = 0x80,
  channel~ : Byte = 0,
  entity~ : Byte = 1,
) -> Bytes {
  Bytes::from_array([
    record_id, 0, 0x51, 0x11, 13, 0x20, id, access, channel, 0,
    0x10, 0, 0x0a, entity, 0, 0xc2, b'P', b'S',
  ])
}

///|
test "saved slot separates presence, completeness and one explicit local FRU group" {
  let sdr = saved_slot_locator() + saved_slot_sensor() +
    saved_slot_locator(record_id=3) + saved_slot_locator(record_id=4, entity=0x82) +
    saved_slot_sensor(owner=0x24) + saved_slot_locator(record_id=5, id=11)
  let sense = b"\x10\x2d\x31"
  let request = b"\x28\x10\x0a"
  let inaccessible = b"\x2c\x10\xcb"
  let missing = inspect_saved_fru_slot(sdr, sense, b"\x14\x2d\x00\x00\xc0\x02", request, inaccessible)
  let unreadable = inspect_saved_fru_slot(sdr, sense, b"\x14\x2d\x00\x00\xc0\x01", request, inaccessible)
  assert_eq(missing.presence, Reported(Absent))
  assert_eq(unreadable.presence, Reported(Present))
  assert_eq(missing.fru, AreaInfoFailed(0xcb))
  assert_eq(unreadable.fru, missing.fru)
  assert_eq(unreadable.sensor_record_id, 2)
  assert_eq(unreadable.local_fru_id, 10)
  assert_eq(unreadable.locator_sources.map(source => source.record_id), [1, 3])
  let available = b"\x2c\x10\x00\x08\x00\x01"
  let no_image = inspect_saved_fru_slot(sdr, sense, b"\x14\x2d\xc1", request, available)
  assert_eq(no_image.presence, PresenceReadFailed(0xc1))
  assert_eq(no_image.fru, ImageNotSupplied(FruInfo::{ size_bytes: 8, word_access: true }))
  let sensor_unavailable = inspect_saved_fru_slot(
    sdr, sense, b"\x14\x2d\x00\x00\xe0\x02", request, available,
    image=Some(b"\x01\x00\x00\x00\x00\x00\x00\xff"),
  )
  assert_eq(sensor_unavailable.presence, Reported(ReadingUnavailable))
  assert_eq(sensor_unavailable.fru, ImageSupplied(
    FruInfo::{ size_bytes: 8, word_access: true },
    FruProductIdentity::{ serial_number: None, asset_tag: None },
  ))
  let generic = inspect_saved_fru_slot(
    saved_slot_sensor(sensor_type=8, event_type=8) + saved_slot_locator(),
    sense, b"\x14\x2d\x00\x00\x40\x01", request, inaccessible,
  )
  assert_eq(generic.presence, Reported(Absent))
}

///|
test "a packed Compact presence ID retains slot and FRU observations" {
  let records = saved_slot_locator() +
    saved_slot_sensor(id_field=b"\x84\x29\xdc\xa6") + saved_slot_locator(record_id=3)
  let result = inspect_saved_fru_slot(
    records, b"\x10\x2d\x31", b"\x14\x2d\x00\x00\xc0\x01\x00",
    b"\x28\x10\x0a", b"\x2c\x10\x00\x08\x00\x00",
  )
  assert_eq(result.presence, Reported(Present))
  assert_eq(result.sensor_record_id, 2)
  assert_eq(result.sensor.raw_name, b"\x29\xdc\xa6")
  assert_eq(result.local_fru_id, 0x0a)
  assert_eq(result.locator_sources.map(source => source.record_id), [1, 3])
  assert_eq(result.fru, ImageNotSupplied(FruInfo::{ size_bytes: 8, word_access: false }))
}

///|
test "saved slot resolves a uniquely declared shared Compact member" {
  let shared = saved_slot_sensor(
    number=0x30, entity=7, sharing=0x13, modifier=0x99, id_field=b"\xc4PSU ",
  )
  let records = shared + saved_slot_locator(entity=8) +
    saved_slot_sensor(record_id=4, owner=0x24, entity=20)
  let result = inspect_saved_fru_slot(
    records, b"\x10\x2d\x31", b"\x14\x2d\x00\x00\xc0\x01\x00",
    b"\x28\x10\x0a", b"\x2c\x10\x00\x08\x00\x00",
  )
  assert_eq(result.sensor_record_id, 2)
  assert_eq(result.sensor.name, Some("PSU AA"))
  assert_eq(
    (result.sensor.number, result.sensor.entity_id, result.sensor.entity_instance),
    (0x31, 10, 8),
  )
  assert_eq(result.presence, Reported(Present))
  assert_eq(result.locator_sources.map(source => source.record_id), [1])
}

///|
test "saved slot rejects ambiguous metadata and unrelated or inconsistent requests" {
  let sensor = saved_slot_sensor()
  let locator = saved_slot_locator()
  let sdr = sensor + locator
  let sense = b"\x10\x2d\x31"
  let present = b"\x14\x2d\x00\x00\xc0\x01"
  let request = b"\x28\x10\x0a"
  let inaccessible = b"\x2c\x10\xcb"
  let image = b"\x01\x00\x00\x00\x00\x00\x00\xff"
  let shared = saved_slot_sensor(record_id=4, number=0x30, sharing=2, entity=2)
  let overlap = "multiple direct SDRs match the saved presence sensor"
  for entry in [
    (sdr + saved_slot_sensor(record_id=4), sense, present, request, inaccessible, None, overlap),
    (sdr + shared, sense, present, request, inaccessible, None, overlap),
    (shared + sdr, sense, present, request, inaccessible, None, overlap),
    (saved_slot_sensor(channel_lun=1) + locator, sense, present, request, inaccessible, None, "no direct Full/Compact SDR matches the saved presence sensor"),
    (saved_slot_sensor(sharing=0x22) + locator, sense, present, request, inaccessible, None, "reserved Compact Sensor ID modifier"),
    (saved_slot_sensor(entity=0x81) + locator, sense, present, request, inaccessible, None, "selected SDR does not describe presence for a physical entity"),
    (saved_slot_sensor(event_type=9) + locator, sense, present, request, inaccessible, None, "selected SDR does not describe presence for a physical entity"),
    (sensor + saved_slot_locator(access=0), sense, present, request, inaccessible, None, "no saved direct local FRU locator matches the selected physical entity"),
    (sensor + saved_slot_locator(channel=0x10), sense, present, request, inaccessible, None, "no saved direct local FRU locator matches the selected physical entity"),
    (sdr + saved_slot_locator(record_id=3, entity=2), sense, present, request, inaccessible, None, "saved local FRU locators disagree with the selected physical entity"),
    (sdr, b"\x10\x2d\x32", present, request, inaccessible, None, "no direct Full/Compact SDR matches the saved presence sensor"),
    (sdr, sense, b"\x14\x27\x00\x00\xc0\x01", request, inaccessible, None, "saved Get Sensor Reading reply header does not match"),
    (sdr, sense, b"\x14\x2d\xc1\x00", request, inaccessible, None, "failed saved Get Sensor Reading reply has unexpected data"),
    (sdr, sense, present, b"\x28\x11\x0a", inaccessible, None, "expected a saved direct LUN-0 Get FRU Inventory Area Info request"),
    (sdr, sense, present, b"\x28\x10\xff", inaccessible, None, "reserved FRU device ID"),
    (sdr, sense, present, b"\x28\x10\x0b", inaccessible, None, "no saved direct local FRU locator matches the selected physical entity"),
    (sdr, sense, present, request, b"\x2c\x11\xcb", None, "invalid saved Get FRU Inventory Area Info reply"),
    (sdr, sense, present, request, inaccessible + b"\x00", None, "failed saved FRU Area Info reply has unexpected data or image"),
    (sdr, sense, present, request, inaccessible, Some(image), "failed saved FRU Area Info reply has unexpected data or image"),
    (sdr, sense, present, request, b"\x2c\x10\x00\x09\x00\x01", None, "invalid declared size or alignment for saved FRU inventory"),
    (sdr, sense, present, request, b"\x2c\x10\x00\x01\x00\x00", None, "invalid declared size or alignment for saved FRU inventory"),
    (sdr, sense, present, request, b"\x2c\x10\x00\x09\x00\x00", Some(image), "stored FRU image size differs from the saved declaration"),
    (sdr, sense, present, request, b"\x2c\x10\x00\x08\x00\x00", Some(b"\x01\x00\x00\x00\x00\x00\x00\x00"), "invalid FRU common header checksum"),
  ] {
    let (records, presence_request, presence_reply, fru_request, fru_reply, image, expected) = entry
    try inspect_saved_fru_slot(records, presence_request, presence_reply, fru_request, fru_reply, image~) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("invalid slot evidence accepted: \{expected}")
    }
  }
}
