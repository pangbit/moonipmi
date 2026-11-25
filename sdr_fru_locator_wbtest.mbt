///|
fn synthetic_fru_locator(body : Bytes) -> SdrRecord raise ProtocolError {
  decode_sdr_record(
    Bytes::from_array([1, 0, 0x51, 0x11, body.length().to_byte()]) + body,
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
