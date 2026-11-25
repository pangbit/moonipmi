///|
test "FRU management names preserve typed text and skip address subrecords" {
  let header = b"\x01\x00\x00\x00\x00\x01\x00\xfe"
  let system = guid_access_record(3, b"\x02R\xe9seau A", false)
  let component = guid_access_record(3, b"\x05Controller board", false)
  let address = guid_access_record(3, b"\x03example.invalid", false)
  let url = guid_access_record(3, b"\x04https://example.invalid/", false)
  let vendor = guid_access_record(0xc0, b"\x02not a name", true)
  let image = decode_fru_inventory(header + system + url + component + address + system + vendor)
  let names = image.recorded_management_names()
  assert_eq(names.map(name => name.kind), [StoredSystemName, StoredComponentName, StoredSystemName])
  assert_eq(names.map(name => name.text), [Some("Réseau A"), Some("Controller board"), Some("Réseau A")])
  assert_eq(names[0].raw, b"R\xe9seau A")
  assert_eq(names[0], names[2])
  assert_eq(image.product_identity().serial_number, None)
  assert_eq(image.product_identity().asset_tag, None)
}

///|
test "FRU management names retain raw bytes at length and display boundaries" {
  let header = b"\x01\x00\x00\x00\x00\x01\x00\xfe"
  let maximum = Bytes::make(254, 0x41)
  let sample : Array[(Byte, Bytes, Bool)] = [
    (2, b"", false),
    (2, b"shorter", false),
    (2, Bytes::make(64, 0x41), true),
    (2, Bytes::make(65, 0x41), false),
    (5, maximum, true),
    (5, b"line\nbreak", false),
    (5, b"trailing\x00", false),
    (5, b"hidden\x80byte", false),
  ]
  for (subtype, raw, display) in sample {
    let body = Bytes::from_array([subtype]) + raw
    let image = decode_fru_inventory(header + guid_access_record(3, body, true))
    let name = image.recorded_management_names()[0]
    assert_eq(name.raw, raw)
    assert_eq(name.text is Some(_), display)
  }
  let no_subtype = decode_fru_inventory(header + guid_access_record(3, b"", true))
  try no_subtype.recorded_management_names() catch {
    ProtocolError(message) => assert_eq(message, "missing FRU Management Access subrecord type")
  } noraise {
    _ => fail("an empty management access payload was accepted")
  }
}
