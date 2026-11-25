///|
test "FRU compatibility declarations preserve order and do not merge masks" {
  let common = b"\x01\x00\x00\x00\x00\x01\x00\xfe"
  let a = guid_access_record(4, b"\x34\x12\x90\x0a\x55\x03\x81\x00\x80", false)
  let b = guid_access_record(5, b"\x57\x01\x00\x0a\x55\x80\x00", false)
  let c = guid_access_record(5, b"\x57\x01\x00\x0a\x55\x7e\xff", true)
  let records = decode_fru_inventory(common + a + b + a + c).compatibility_declarations()
  assert_eq(records.map(row => row.kind), [BaseCompatibility, ExtendedCompatibility, BaseCompatibility, ExtendedCompatibility])
  assert_eq(records.map(row => row.start_code()), [Some(3), None, Some(3), Some(0x7e)])
  assert_eq(records.map(row => row.entity_id), [0x0a, 0x0a, 0x0a, 0x0a])
  assert_eq(records.map(row => row.base_code), [0x55, 0x55, 0x55, 0x55])
  assert_eq(records[0].defining_vendor_raw, b"\x34\x12\x90")
  assert_eq(records[0].range_mask_raw, b"\x81\x00\x80")
  assert_eq(records[1].start_code_raw, 0x80)
  assert_eq(records[1].range_mask_raw, b"\x00")
  assert_eq(decode_fru_inventory(common + c).compatibility_declarations(), [records[3]])
}

///|
test "FRU compatibility declarations reject truncated bodies and leave reserved start codes raw" {
  let common = b"\x01\x00\x00\x00\x00\x01\x00\xfe"
  let kinds : Array[Byte] = [4, 5]
  for kind in kinds {
    let malformed = decode_fru_inventory(common + guid_access_record(kind, b"\x00\x00\x00\x00\x00\x00", true))
    try malformed.compatibility_declarations() catch {
      ProtocolError(message) => assert_eq(message, "FRU compatibility record must contain at least 7 bytes")
    } noraise {
      _ => fail("compatibility record missing a mask byte")
    }
  }
  let reserved : Array[Byte] = [0, 0x7f, 0xff]
  for code in reserved {
    let data = b"\x34\x12\x00\x0a\x55" + Bytes::from_array([code, 1])
    let decoded = decode_fru_inventory(common + guid_access_record(4, data, true)).compatibility_declarations()
    assert_eq(decoded[0].start_code(), None)
    assert_eq(decoded[0].start_code_raw, code)
  }
}
