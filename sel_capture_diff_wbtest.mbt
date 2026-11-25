///|
fn compare_test_sel(row_id : Byte, marker : Byte) -> Bytes {
  let body : Array[Byte] = Array::make(16, 0)
  body[0] = row_id
  body[2] = 0xe0
  body[15] = marker
  Bytes::from_array(body)
}

///|
test "SEL capture comparison preserves surplus duplicates and side order" {
  let a = compare_test_sel(2, 17)
  let b = compare_test_sel(9, 40)
  let c = compare_test_sel(9, 41)
  let diff = compare_sel_captures(a + b + a, c + a + c)
  assert_eq(diff.exact_matches, 1)
  assert_eq(diff.only_before.map(r => r.raw), [b, a])
  assert_eq(diff.only_after.map(r => r.raw), [c, c])
}

///|
test "SEL capture comparison pairs reordered rows without inferring sequence" {
  let a = compare_test_sel(2, 40)
  let b = compare_test_sel(11, 41)
  let diff = compare_sel_captures(a + a + b, a + b + a)
  assert_eq(diff.exact_matches, 3)
  assert_true(diff.only_before.is_empty())
  assert_true(diff.only_after.is_empty())
  let empty = compare_sel_captures(b"", b"")
  assert_eq(empty.exact_matches, 0)
  assert_true(empty.only_before.is_empty() && empty.only_after.is_empty())
}

///|
test "SEL capture comparison rejects corruption or bounds on either input" {
  let complete = compare_test_sel(2, 40)
  for
    (before, after) in [
      (b"\xff", complete),
      (complete, b"\xff"),
      (complete + complete, complete),
      (complete, complete + complete),
    ] {
    let diff = Ok(compare_sel_captures(before, after, max_records=1)) catch {
      e => Err(e)
    }
    guard diff is Err(_) else {
      fail("accepted incomplete or over-limit capture")
    }
  }
}
