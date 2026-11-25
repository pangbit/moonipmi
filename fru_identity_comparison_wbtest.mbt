///|
fn identity_comparison_image(
  serial : Bytes,
  tag : Bytes,
  language~ : Byte = 0,
) -> FruInventory raise {
  fru_localized_area(4, language, [
    b"\xc0", b"\xc0", b"\xc0", b"\xc0", serial, tag, b"\xc0",
  ])
}

///|
test "FRU identity comparison keeps two fields and missing sides separate" {
  let old = identity_comparison_image(b"\xc6SN-010", b"\xc6AT-OLD").product_identity()
  let current = identity_comparison_image(b"\xc6SN-010", b"\xc6AT-NEW").product_identity()
  let compare = old.compare(current)
  assert_eq(compare.serial_number, SameReadable("SN-010"))
  assert_eq(
    compare.asset_tag,
    DifferentReadable(before="AT-OLD", after="AT-NEW"),
  )
  let binary = identity_comparison_image(b"\xc6SN-020", b"\x02\x01\x02").product_identity()
  let with_missing = old.compare(binary)
  assert_eq(
    with_missing.serial_number,
    DifferentReadable(before="SN-010", after="SN-020"),
  )
  assert_eq(
    with_missing.asset_tag,
    NotComparable(before=Some("AT-OLD"), after=None),
  )
  assert_eq(
    binary.compare(old).asset_tag,
    NotComparable(before=None, after=Some("AT-OLD")),
  )
  assert_eq(
    binary.compare(binary).asset_tag,
    NotComparable(before=None, after=None),
  )
  let absent = decode_fru_inventory(b"\x01\x00\x00\x00\x00\x00\x00\xff").product_identity()
  assert_eq(
    absent.compare(absent).serial_number,
    NotComparable(before=None, after=None),
  )
  assert_eq(
    absent.compare(current).serial_number,
    NotComparable(before=None, after=Some("SN-010")),
  )
}

///|
test "FRU identity comparison does not fold case space or Unicode" {
  let older = identity_comparison_image(
    b"\xc4SN-X",
    b"\xc4\x41\x00\xe9\x00",
    language=135,
  ).product_identity()
  let newer = identity_comparison_image(
    b"\xc5sn-x ",
    b"\xc6\x41\x00\x65\x00\x01\x03",
    language=135,
  ).product_identity()
  let compare = older.compare(newer)
  assert_eq(
    compare.serial_number,
    DifferentReadable(before="SN-X", after="sn-x "),
  )
  assert_eq(compare.asset_tag, DifferentReadable(before="Aé", after="Aé"))
  assert_eq(older.compare(older).asset_tag, SameReadable("Aé"))
}
