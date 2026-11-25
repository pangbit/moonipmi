///|
fn guid_access_record(kind : Byte, body : Bytes, last : Bool) -> Bytes {
  let content = body.to_array()
  let header : Array[Byte] = [
    kind, if last { 0x82 } else { 0x02 }, body.length().to_byte(), checksum(content[:]),
  ]
  header.push(checksum(header[:]))
  Bytes::from_array(header) + body
}

///|
test "FRU System Unique ID preserves SMBIOS bytes duplicates and placeholders" {
  let common = b"\x01\x00\x00\x00\x00\x01\x00\xfe"
  let first = b"\x33\x22\x11\x00\x55\x44\x77\x66\x88\x99\xaa\xbb\xcc\xdd\xee\xff"
  let blank = Bytes::make(16, 0)
  let unset = Bytes::make(16, 0xff)
  let file = common + guid_access_record(3, b"\x07" + first, false) +
    guid_access_record(3, b"\x01ignored URL bytes", false) +
    guid_access_record(3, b"\x07" + blank, false) +
    guid_access_record(3, b"\x07" + unset, false) +
    guid_access_record(0xc0, b"\x07" + blank, false) +
    guid_access_record(3, b"\x07" + first, true)
  let inventory = decode_fru_inventory(file)
  let records = inventory.recorded_system_guids()
  assert_eq(records.map(value => value.raw), [first, blank, unset, first])
  assert_eq(records.map(value => value.status()), [FruGuidDeclared, FruGuidNotPresent, FruGuidUnset, FruGuidDeclared])
  assert_eq(inventory.product_identity().serial_number, None)
  assert_eq(inventory.product_identity().asset_tag, None)
}

///|
test "FRU System Unique ID rejects missing type and wrong selected length" {
  let common = b"\x01\x00\x00\x00\x00\x01\x00\xfe"
  for body in [b"", b"\x07" + Bytes::make(15, 0), b"\x07" + Bytes::make(17, 0)] {
    let inventory = decode_fru_inventory(common + guid_access_record(3, body, true))
    try inventory.recorded_system_guids() catch {
      ProtocolError(_) => ()
    } noraise {
      _ => fail("malformed System Unique ID record was accepted")
    }
  }
  assert_true(decode_fru_inventory(common + guid_access_record(3, b"\x06x", true)).recorded_system_guids().is_empty())
}
