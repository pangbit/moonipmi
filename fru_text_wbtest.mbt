///|
fn fru_localized_area(kind : Int32, language : Byte, fields : Array[Bytes]) -> FruInventory raise {
  let area : Array[Byte] = [1, 0, language]
  if kind == 3 {
    append(area, b"\x00\x00\x00")
  }
  for field in fields {
    append(area, field)
  }
  area.push(0xc1)
  let length = ((area.length() + 1 + 7) / 8) * 8
  while area.length() < length {
    area.push(0)
  }
  area[1] = (length / 8).to_byte()
  fru_test_checksum(area, 0, length)
  let common : Array[Byte] = [1, 0, 0, 0, 0, 0, 0, 0]
  common[kind] = 1
  fru_test_checksum(common, 0, 8)
  decode_fru_inventory(Bytes::from_array(common) + Bytes::from_array(area))
}

///|
test "FRU localized fields follow language and serial exceptions" {
  let inventory = fru_localized_area(4, 135, [
    b"\xc6\x35\x75\x3d\xd8\x0b\xdd", // 电🔋
    b"\xc2\x90\x6e", b"\xc0", b"\xc0", b"\xc4S-\xe9Z",
    b"\xc8\x44\x8d\xa7\x4e\x2d\x00\xb0\x65", b"\xc2\x32\x75",
  ])
  guard inventory.product is Some(product) else { fail("expected localized Product Area") }
  assert_eq(product.language_code, Some(135))
  assert_eq(product.fields[0].text, Some("电🔋"))
  assert_eq(product.fields[1].text, Some("源"))
  assert_eq(product.fields[6].text, Some("甲"))
  assert_eq(product.fields[4].raw, b"S-\xe9Z")
  let identity = inventory.product_identity()
  assert_eq(identity.serial_number, Some("S-éZ"))
  assert_eq(identity.asset_tag, Some("资产-新"))

  let board_image = fru_localized_area(3, 27, [
    b"\xc4M\x00\xe9\x00", b"\xc0", b"\xc4B-\xe9Z", b"\xc0", b"\xc2A\xff",
  ])
  guard board_image.board is Some(board) else { fail("expected localized Board Area") }
  assert_eq(board.fields[0].text, Some("Mé"))
  assert_eq(board.fields[2].text, Some("B-éZ"))
  assert_eq(board.fields[4].text, Some("Aÿ"))
}

///|
test "FRU localized fields accept both English codes and preserve malformed text raw" {
  for code in [0, 25] {
    let data = fru_test_image(4, language=code, first_field=b"\xc4Caf\xe9")
    let product = decode_fru_inventory(Bytes::from_array(data)).product.unwrap()
    assert_eq(product.fields[0].text, Some("Café"))
  }
  let bad = [
    b"\x31\x00\x32", b"\x3d\xd8", b"\x0b\xdd", b"\x3d\xd8\x41\x00",
    b"\x1b\x00", b"\x28\x20", b"\x2e\x20", b"\xfe\xff",
  ]
  for raw in bad {
    let field = Bytes::from_array([(0xc0 | raw.length()).to_byte()]) + raw
    let product = decode_fru_inventory(Bytes::from_array(fru_test_image(4, language=135, first_field=field))).product.unwrap()
    assert_eq(product.fields[0].text, None)
    assert_eq(product.fields[0].raw, raw)
  }
  let missing = fru_localized_area(4, 0xff, [
    b"\xc2\x35\x75", b"\xc0", b"\xc0", b"\xc0", b"\xc4S-\xe9Z", b"\xc2\x32\x75", b"\xc0",
  ])
  assert_eq(missing.product.unwrap().fields[0].text, None)
  assert_eq(missing.product_identity().serial_number, Some("S-éZ"))
  assert_eq(missing.product_identity().asset_tag, None)
}
