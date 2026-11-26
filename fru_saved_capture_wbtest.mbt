///|
fn saved_fru_read_pair(
  id : Byte,
  offset : Int32,
  requested : Byte,
  reply : Bytes,
) -> Bytes {
  let len = reply.length()
  Bytes::from_array([
    id, offset.to_byte(), (offset >> 8).to_byte(), requested,
    len.to_byte(), (len >> 8).to_byte(),
  ]) + reply
}

///|
test "saved FRU length compares byte counts in either access mode" {
  for mode in [b"\x00", b"\x01"] {
    let info = decode_saved_fru_area_info(b"\x2c\x10\x00\x08\x00" + mode)
    assert_eq(info.compare_image_length(7L, same_record_and_capture=true), Shorter)
    assert_eq(info.compare_image_length(8L, same_record_and_capture=true), Equal)
    assert_eq(info.compare_image_length(9L, same_record_and_capture=true), Longer)
  }
}

///|
test "saved FRU length requires a common record and capture declaration" {
  let info = decode_saved_fru_area_info(b"\x2c\x10\x00\x08\x00\x01")
  try info.compare_image_length(8L, same_record_and_capture=false) catch {
    ProtocolError(reason) => assert_eq(reason, "declare that the FRU report and image belong to the same record and capture")
  } noraise {
    _ => fail("unexpected image length comparison")
  }
}

///|
test "saved FRU Area Info keeps byte size independent of access mode" {
  let bytes = decode_saved_fru_area_info(b"\x2c\x10\x00\x34\x12\x00")
  let words = decode_saved_fru_area_info(b"\x2c\x10\x00\x34\x12\x01")
  assert_eq((bytes.size_bytes, bytes.word_access), (4660, false))
  assert_eq((words.size_bytes, words.word_access), (4660, true))
}

///|
test "saved FRU Area Info preserves a reported zero size" {
  let info = decode_saved_fru_area_info(b"\x2c\x10\x00\x00\x00\x01")
  assert_eq((info.size_bytes, info.word_access), (0, true))
}

///|
test "saved FRU captures use actual short progress in bytes and words" {
  let image = b"\x01\x00\x00\x00\x00\x00\x00\xff"
  let byte_info = b"MFI1\x0a\x04\x00\x00\x08\x00\x00"
  let word_info = b"MFI1\x0a\x04\x00\x00\x08\x00\x01"
  let first_bytes = saved_fru_read_pair(0x0a, 0, 8, b"\x00\x03" + slice(image, 0, 3))
  let last_bytes = saved_fru_read_pair(0x0a, 3, 5, b"\x00\x05" + slice(image, 3, 8))
  let first_words = saved_fru_read_pair(0x0a, 0, 8, b"\x00\x01" + slice(image, 0, 2))
  let last_words = saved_fru_read_pair(0x0a, 1, 6, b"\x00\x03" + slice(image, 2, 8))
  let bytes = decode_fru_read_capture(byte_info + first_bytes + last_bytes, max_bytes=8)
  let words = decode_fru_read_capture(word_info + first_words + last_words)
  assert_eq(bytes.local_device_id, 0x0a)
  assert_eq(words.local_device_id, 0x0a)
  assert_eq(bytes.info, { size_bytes: 8, word_access: false })
  assert_eq(words.info, { size_bytes: 8, word_access: true })
  assert_eq(bytes.inventory, decode_fru_inventory(image))
  assert_eq(words.inventory, bytes.inventory)
}

///|
test "saved FRU captures reject errors, changed IDs, gaps and corrupted images" {
  let image = b"\x01\x00\x00\x00\x00\x00\x00\xff"
  let info = b"MFI1\x0a\x04\x00\x00\x08\x00\x00"
  let word_info = b"MFI1\x0a\x04\x00\x00\x08\x00\x01"
  let first = saved_fru_read_pair(0x0a, 0, 8, b"\x00\x03" + slice(image, 0, 3))
  let entire = saved_fru_read_pair(0x0a, 0, 8, b"\x00\x08" + image)
  let retained : Array[(Bytes, String)] = [
    (b"BAD!", "expected a bounded MFI1 FRU capture"),
    (b"MFI1", "saved FRU Area Info pair is incomplete"),
    (b"MFI1\xff\x01\x00\x81", "reserved FRU device ID"),
    (b"MFI1\x0a\x00\x00", "invalid saved FRU Area Info reply length"),
    (b"MFI1\x0a\x01\x00\x81", "Get FRU Inventory Area Info failed (completion code 129)"),
    (b"MFI1\x0a\x04\x00\x00\x07\x00\x01", "saved FRU inventory exceeds byte limit or is too small"),
    (b"MFI1\x0a\x04\x00\x00\x09\x00\x01", "word-access FRU size must be even"),
    (info + b"\x0a", "truncated saved Read FRU Data pair"),
    (info + first, "saved FRU inventory is incomplete"),
    (info + first + saved_fru_read_pair(0x0b, 3, 5, b"\x00\x05" + slice(image, 3, 8)), "saved FRU read changed local device ID"),
    (info + first + saved_fru_read_pair(0x0a, 4, 4, b"\x00\x04" + slice(image, 4, 8)), "saved FRU read offset does not continue the inventory"),
    (info + saved_fru_read_pair(0x0a, 0, 9, b"\x00\x08" + image), "saved FRU read request has an invalid byte count"),
    (info + saved_fru_read_pair(0x0a, 0, 8, b""), "invalid saved Read FRU Data reply length"),
    (info + saved_fru_read_pair(0x0a, 0, 8, b"\x81"), "Read FRU Data failed (completion code 129)"),
    (info + saved_fru_read_pair(0x0a, 0, 8, b"\x00"), "missing saved FRU returned count"),
    (info + saved_fru_read_pair(0x0a, 0, 8, b"\x00\x00"), "saved FRU returned count or length mismatch"),
    (word_info + entire, "saved FRU returned count or length mismatch"),
    (info + entire + first, "unexpected data after the complete FRU inventory"),
    (info + saved_fru_read_pair(0x0a, 0, 8, b"\x00\x08" + slice(image, 0, 7) + b"\x00"), "invalid FRU common header checksum"),
  ]
  for input in retained {
    let (data, expected) = input
    try decode_fru_read_capture(data) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("inconsistent saved FRU accepted")
    }
  }
}
