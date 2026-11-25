///|
fn sdr_diff_row(id : Byte, kind : Byte, body : Bytes) -> Bytes {
  Bytes::from_array([id, 0, 0x51, kind, body.length().to_byte()]) + body
}

///|
test "SDR capture comparison preserves framing, distinct rows and duplicate counts" {
  let a = sdr_diff_row(2, 0xf1, b"")
  let b = sdr_diff_row(9, 0x11, b"\x01\x02\x03")
  let c = sdr_diff_row(9, 0x11, b"\x01\x02\xff")
  let d = sdr_diff_row(13, 0x11, b"\x01\x02\x03")
  let large = sdr_diff_row(15, 0xd0, Bytes::make(255, 0xaa))
  assert_eq(decode_sdr_record(large).captured_bytes(), large)
  let diff = compare_sdr_captures(a + b + a + large, c + a + large + d + c)
  assert_eq(diff.exact_matches, 2)
  assert_eq(diff.only_before.map(row => row.captured_bytes()), [b, a])
  assert_eq(diff.only_after.map(row => row.captured_bytes()), [c, d, c])
  let same = compare_sdr_captures(a + b + a + large, large + a + a + b)
  assert_eq(same.exact_matches, 4)
  assert_true(same.only_before.is_empty() && same.only_after.is_empty())
  assert_eq(compare_sdr_captures(b"", b"").exact_matches, 0)
}

///|
test "SDR capture comparison rejects bad framing on either side before results" {
  let complete = sdr_diff_row(2, 0xf1, b"\x01")
  let old_format = b"\x02\x00\x50\xf1\x00"
  for (before, after, expected) in [
    (b"\xff", complete, "before SDR capture: SDR capture has an incomplete record header"),
    (complete, b"\x02\x00\x51\xf1\x01", "after SDR capture: SDR capture has an incomplete record body"),
    (complete, old_format, "after SDR capture: unsupported SDR record version"),
    (complete + complete, complete, "before SDR capture: SDR capture exceeds record limit"),
    (complete, complete + complete, "after SDR capture: SDR capture exceeds record limit"),
  ] {
    try compare_sdr_captures(before, after, max_records=1) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("expected invalid SDR capture error")
    }
  }
}
