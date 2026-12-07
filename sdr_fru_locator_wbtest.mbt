///|
fn synthetic_fru_locator(
  body : Bytes,
  id~ : Int32 = 1,
) -> SdrRecord raise ProtocolError {
  decode_sdr_record(
    Bytes::from_array([
      id.to_byte(),
      (id >> 8).to_byte(),
      0x51,
      0x11,
      body.length().to_byte(),
    ]) +
    body,
  )
}

///|
test "stored local FRU locator names and entity identity are typed" {
  guard synthetic_fru_locator(
      b"\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x44\xc4PSU1",
    ).fru_locator()
    is Some(loc) else {
    fail("expected a standard local locator")
  }
  assert_eq(loc.device, LogicalId(0x0a))
  assert_eq(loc.access_address, 0x20)
  assert_eq(loc.channel(), 0)
  assert_eq(loc.local_standard_id(), Some(0x0a))
  assert_eq(
    (loc.entity_id, loc.entity_instance, loc.logical_entity),
    (10, 1, false),
  )
  assert_eq(loc.oem, 0x44)
  assert_eq(loc.id_type_length, 0xc4)
  assert_eq(loc.raw_name, b"PSU1")
  assert_eq(loc.name, Some("PSU1"))
}

///|
test "physical FRU locator address does not become a local logical ID" {
  guard synthetic_fru_locator(
      b"\x20\xa2\x11\x30\x40\x0e\x02\x08\x87\x00\xc4DIMM",
    ).fru_locator()
    is Some(loc) else {
    fail("expected a stored physical address")
  }
  assert_eq(loc.device, PhysicalAddress(0xa2))
  assert_eq((loc.access_lun, loc.private_bus, loc.channel_byte), (2, 1, 0x30))
  assert_eq(loc.channel(), 3)
  assert_eq(loc.routing_extension, 0x40)
  assert_eq(
    (loc.entity_id, loc.entity_instance, loc.logical_entity),
    (8, 7, true),
  )
  assert_eq(loc.local_standard_id(), None)
}

///|
test "local ID inference refuses reserved and routed FRU locators" {
  for
    body in [
      b"\x20\xff\x80\x00\x00\x10\x00\x0a\x01\x00\x00", b"\x22\x0a\x80\x00\x00\x10\x00\x0a\x01\x00\x00",
      b"\x20\x0a\x88\x00\x00\x10\x00\x0a\x01\x00\x00", b"\x20\x0a\x81\x00\x00\x10\x00\x0a\x01\x00\x00",
      b"\x20\x0a\x80\x10\x00\x10\x00\x0a\x01\x00\x00", b"\x20\x0a\x80\x00\x80\x10\x00\x0a\x01\x00\x00",
      b"\x20\x0a\x80\x00\x00\x0e\x02\x0a\x01\x00\x00",
    ] {
    guard synthetic_fru_locator(body).fru_locator() is Some(loc) else {
      fail("expected an inspectable locator")
    }
    assert_eq(loc.local_standard_id(), None)
  }
}

///|
test "locator names preserve unsupported bytes and empty fields" {
  for
    (descriptor, raw) in [
      (b"\x00", b""),
      (b"\xc0", b""),
      (b"\xc2", b"\xf1\xf2"),
      (b"\x44", b"\x12\x34"),
      (b"\x84", b"\x61\x08\x1a"),
    ] {
    let body = b"\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00" + descriptor + raw
    guard synthetic_fru_locator(body).fru_locator() is Some(loc) else {
      fail("expected recorded locator metadata")
    }
    assert_eq(loc.raw_name, raw)
    assert_eq(loc.name, None)
  }
}

///|
test "malformed locator lengths and unrelated SDR types are distinct" {
  let prefix = b"\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00"
  for
    body in [
      prefix,
      prefix + b"\xc1X",
      prefix + b"\xc3AA",
      prefix + b"\x00X",
      prefix + b"\xdf",
    ] {
    let result = Ok(synthetic_fru_locator(body).fru_locator()) catch {
      e => Err(e)
    }
    guard result is Err(_) else { fail("accepted invalid locator length") }
  }
  assert_eq(decode_sdr_record(b"\x01\x00\x51\xc0\x00").fru_locator(), None)
}

///|
test "FRU locator grouping retains aliases, repeat rows and first-seen order" {
  let first = synthetic_fru_locator(
    b"\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00\xc4PSU1",
    id=0x0140,
  )
  let other = synthetic_fru_locator(
    b"\x20\x07\x80\x00\x00\x10\x00\x0a\x02\x00\xc4PSU2",
    id=2,
  )
  let physical = synthetic_fru_locator(
    b"\x20\x0a\x00\x00\x00\x10\x00\x0a\x01\x00\xc4Phys",
    id=3,
  )
  let foreign = synthetic_fru_locator(
    b"\x20\x0a\x80\x10\x00\x10\x00\x0a\x01\x00\xc4Rout",
    id=4,
  )
  let alternate = synthetic_fru_locator(
    b"\x20\x0a\x80\x00\x00\x10\x00\x0a\x03\x00\xc5Alias",
    id=5,
  )
  let records = [first, physical, other, foreign, alternate, first]
  let groups = group_local_fru_locators(records[:])
  assert_eq(groups.map(g => g.id), [0x0a, 7])
  assert_eq(groups[0].sources.map(s => s.record_id), [0x0140, 5, 0x0140])
  assert_eq(groups[0].sources.map(s => s.locator.name), [
    Some("PSU1"),
    Some("Alias"),
    Some("PSU1"),
  ])
  assert_eq(groups[0].sources.map(s => s.locator.entity_instance), [1, 3, 1])
  assert_eq(groups[1].sources.map(s => s.record_id), [2])
}

///|
test "saved logical FRU locators distinguish the same name and device ID by address and channel" {
  let by_address = synthetic_fru_locator(
    b"\x22\x0a\x80\x00\x00\x10\x00\x0a\x61\x00\xc4PSU1",
    id=1,
  )
  let by_channel = synthetic_fru_locator(
    b"\x22\x0a\x80\x10\x00\x10\x00\x0a\x61\x00\xc4PSU1",
    id=2,
  )
  let direct = synthetic_fru_locator(
    b"\x20\x0a\x80\x00\x00\x10\x00\x0a\x61\x00\xc4PSU1",
    id=3,
  )
  let records = [by_address, by_channel, direct]
  let scopes = []
  for record in records {
    guard record.fru_locator() is Some(locator) else {
      fail("expected a saved FRU locator")
    }
    assert_eq(locator.device, LogicalId(0x0a))
    assert_eq(locator.name, Some("PSU1"))
    assert_eq(locator.entity_instance, 0x61)
    scopes.push((locator.access_address, locator.channel(), locator.access_lun))
  }
  assert_eq(scopes, [(0x22, 0, 0), (0x22, 1, 0), (0x20, 0, 0)])
  let groups = group_local_fru_locators(records[:])
  assert_eq(groups.length(), 1)
  assert_eq(groups[0].sources.map(source => source.record_id), [3])
}

///|
test "FRU locator grouping never discards invalid typed input and returns no partial group" {
  let good = synthetic_fru_locator(
    b"\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00\x00",
  )
  let bad = synthetic_fru_locator(b"\x20\x0a")
  let records = [good, bad]
  let result = Ok(group_local_fru_locators(records[:])) catch { e => Err(e) }
  guard result is Err(_) else {
    fail("expected malformed locator to fail grouping")
  }
  assert_true(group_local_fru_locators([]).is_empty())
}
