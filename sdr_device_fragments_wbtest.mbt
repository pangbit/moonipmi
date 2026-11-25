///|
fn saved_sdr_pair(
  reservation : Int32,
  id : Int32,
  offset : Byte,
  count : Byte,
  reply : Bytes,
) -> Bytes {
  let len = reply.length()
  Bytes::from_array([
    reservation.to_byte(), (reservation >> 8).to_byte(), id.to_byte(),
    (id >> 8).to_byte(), offset, count, len.to_byte(), (len >> 8).to_byte(),
  ]) + reply
}

///|
test "saved Device SDR fragments assemble complete records through header splits" {
  let row = b"\x34\x12\x51\xc1\x04\x00\x55\xaa\xff"
  let hdr = b"\x00\x86\x12"
  for selector in [0, 0x1234] {
    let first = saved_sdr_pair(0, selector, 0, 3, hdr + slice(row, 0, 3))
    let second = saved_sdr_pair(0xfe20, selector, 3, 2, hdr + slice(row, 3, 5))
    let tail = saved_sdr_pair(0xfe20, selector, 5, 4, hdr + slice(row, 5, 9))
    let found = decode_device_sdr_fragment_capture(b"MDS1" + first + second + tail)
    assert_eq(found.record, decode_sdr_record(row))
    assert_eq(found.next_record_id, Some(0x1286))
  }
  let largest = b"\x20\x11\x51\xc1\xff" + Bytes::make(255, 0xef)
  let whole = saved_sdr_pair(0, 0x1120, 0, 255, b"\x00\xff\xff" + largest)
  let found = decode_device_sdr_fragment_capture(b"MDS1" + whole)
  assert_eq(found.record, decode_sdr_record(largest))
  assert_eq(found.next_record_id, None)
}

///|
test "saved Device SDR fragments reject changed, incomplete and mixed reads" {
  let head = b"\x34\x12\x51\xc1\x04"
  let data = b"\x00\x55\xaa\xff"
  let hdr = b"\x00\x86\x12"
  let first = saved_sdr_pair(0, 0x1234, 0, 5, hdr + head)
  let half = saved_sdr_pair(0x3412, 0x1234, 5, 2, hdr + slice(data, 0, 2))
  let last = saved_sdr_pair(0x3412, 0x1234, 5, 4, hdr + data)
  let bad_cases : Array[(Bytes, String)] = [
    (b"", "saved Device SDR capture is incomplete"),
    (first, "saved Device SDR capture is incomplete"),
    (b"\x00", "truncated MDS1 request pair"),
    (b"\x00\x00\x34\x12\x00\x05\x00\x00", "invalid MDS1 reply length"),
    (saved_sdr_pair(1, 0x1234, 0, 5, hdr + head), "saved Device SDR initial request must use reservation zero"),
    (first + saved_sdr_pair(1, 0x1234, 6, 4, hdr + data), "saved Device SDR fragment offset does not continue the record"),
    (first + saved_sdr_pair(0, 0x1234, 5, 4, hdr + data), "saved Device SDR continuation needs a nonzero reservation"),
    (first + saved_sdr_pair(1, 0x1235, 5, 4, hdr + data), "saved Device SDR request changed record selector"),
    (first + half + saved_sdr_pair(9, 0x1234, 7, 2, hdr + slice(data, 2, 4)), "saved Device SDR continuation changed reservation"),
    (first + saved_sdr_pair(1, 0x1234, 5, 4, b"\x00\x87\x12" + data), "saved Device SDR next-record ID changed"),
    (first + saved_sdr_pair(1, 0x1234, 5, 4, b"\x80"), "saved Device SDR reports that the record changed"),
    (first + saved_sdr_pair(1, 0x1234, 5, 4, b"\xca"), "saved Get Device SDR failed (completion code 202)"),
    (first + saved_sdr_pair(1, 0x1234, 5, 3, hdr + data), "saved Device SDR fragment length does not match the request"),
    (first + saved_sdr_pair(1, 0x1234, 5, 5, hdr + data + b"\x00"), "saved Device SDR fragments exceed the declared record length"),
    (first + last + first, "unexpected data after the complete Device SDR"),
    (saved_sdr_pair(0, 0x1234, 0, 255, hdr + head), "saved whole Device SDR reply is incomplete"),
    (saved_sdr_pair(0, 0x1235, 0, 255, hdr + head + data), "Device SDR record identity mismatch"),
    (saved_sdr_pair(0, 0x1234, 0, 255, hdr + b"\x34\x12\x01\xc1\x04" + data), "unsupported SDR record version"),
  ]
  for (bytes, expected) in bad_cases {
    try decode_device_sdr_fragment_capture(b"MDS1" + bytes) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("inconsistent saved fragments were accepted")
    }
  }
}
