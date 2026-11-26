///|
test "stored Compact sharing preserves the fields independently" {
  // Fixed Compact discrete sensor fields up to the two sharing bytes.
  let before = b"\x01\x00\x51\x02\x1e\x20\x00\x31\x0a\x01\x63\x40\x25\x6f\x07\x00\x07\x00\x07\x00\xc0\x00\x00"
  let after = Bytes::make(6, 0) + b"\xc3PSU"
  for (fields, count, code, label, offset, increments) in [
    (b"\x43\x05", 3, b'\x00', Some("numeric"), 5, false),
    (b"\x93\x9a", 3, b'\x01', Some("alpha"), 26, true),
    (b"\x00\x00", 0, b'\x00', Some("numeric"), 0, false),
    (b"\x22\x00", 2, b'\x02', None, 0, false),
    (b"\x32\x00", 2, b'\x03', None, 0, false),
  ] {
    let record = decode_sdr_record(before + fields + after)
    let sharing = record.stored_compact_sharing().unwrap()
    assert_eq(sharing.share_count, count)
    assert_eq(sharing.modifier_type_raw, code)
    assert_eq(sharing.modifier_label(), label)
    assert_eq(sharing.modifier_offset, offset)
    assert_eq(sharing.entity_instance_increments, increments)
  }
  let full = decode_sdr_record(saved_reading_record())
  assert_eq(full.stored_compact_sharing(), None)
}
