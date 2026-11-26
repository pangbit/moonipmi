///|
test "saved SEL entry separates selectors, request identity and reported next ID" {
  let raw = b"\x21\x00\x02\x00\x00\x00\x20\x20\x00\x04\x25\x31\x6f\x00\xff\xff"
  let oem_row = b"\x17\x00\xf0" + Bytes::make(13, 0xa5)
  let first = decode_saved_sel_entry(
    b"\x28\x43\x00\x00\x00\x00\x00\xff",
    b"\x2c\x43\x00\x17\x00" + raw,
  )
  assert_eq(first.requested_selector, 0)
  assert_eq(first.record, decode_sel_record(raw))
  assert_eq(first.next_record_id, Some(0x17))
  let last = decode_saved_sel_entry(
    b"\x28\x43\x00\x00\xff\xff\x00\xff",
    b"\x2c\x43\x00\xff\xff" + oem_row,
  )
  assert_eq(last.requested_selector, 0xffff)
  assert_eq(last.record, decode_sel_record(oem_row))
  assert_eq(last.next_record_id, None)
  let exact = decode_saved_sel_entry(
    b"\x28\x43\x00\x00\x21\x00\x00\xff",
    b"\x2c\x43\x00\xff\xff" + raw,
  )
  assert_eq(exact.requested_selector, 0x21)
  assert_eq(exact.record.raw, raw)
}

///|
test "saved SEL clock preserves the unsigned timestamp" {
  assert_eq(decode_saved_sel_time(b"\x2c\x48\x00\x00\xf1\x53\x65"), 1700000000U)
  assert_eq(decode_saved_sel_time(b"\x2c\x48\x00\xff\xff\xff\xff"), 0xffffffffU)
}

///|
test "saved SEL offset distinguishes a signed value and zero from unspecified" {
  assert_eq(decode_saved_sel_time_utc_offset_minutes(b"\x2c\x5c\x00\xb6\xfe"), Some(-330))
  assert_eq(decode_saved_sel_time_utc_offset_minutes(b"\x2c\x5c\x00\x00\x00"), Some(0))
  assert_eq(decode_saved_sel_time_utc_offset_minutes(b"\x2c\x5c\x00\xff\x07"), None)
}

///|
test "saved SEL info preserves overflow independently of count and space" {
  let zero = decode_saved_sel_info(
    b"\x2c\x40\x00\x51\x00\x00\xff\xff" + Bytes::make(8, 0xff) + b"\x80",
  )
  assert_eq(zero.entries, 0)
  assert_true(zero.overflow_reported())
  assert_eq(zero.free_space, 0xffff)
  assert_eq((zero.last_addition, zero.last_erase), (0xffffffffU, 0xffffffffU))
  let report = decode_saved_sel_info(
    b"\x2c\x40\x00\x51\x02\x01\xfe\xff\x00\xf1\x53\x65\x00\x00\x00\x00\x08",
  )
  assert_eq(report.entries, 258)
  assert_false(report.overflow_reported())
  assert_eq(report.free_space, 65534)
  assert_eq((report.last_addition, report.last_erase), (1700000000U, 0U))
}

///|
test "saved SEL count keeps a zero report without a chain separate" {
  let zero = b"\x2c\x40\x00\x51\x00\x00\xff\xff" + Bytes::make(9, 0)
  guard compare_saved_sel_entry_count(zero, [], same_log_and_batch=true) is ReportedZeroOnly else {
    fail("expected only the reported zero")
  }
  let whole = (
    b"\x28\x43\x00\x00\x00\x00\x00\xff",
    b"\x2c\x43\x00\xff\xff\x17\x00\xf0" + Bytes::make(13, 0xa5),
  )
  guard compare_saved_sel_entry_count(zero, [whole], same_log_and_batch=true)
    is Compared(reported=0, saved=1) else {
    fail("expected both counts from the zero report and the supplied chain")
  }
  try compare_saved_sel_entry_count(zero, [], same_log_and_batch=false) catch {
    ProtocolError(message) => assert_eq(message, "declare that the SEL report and entries come from the same log and batch")
  } noraise {
    _ => fail("expected an explicit common log and batch declaration")
  }
}

///|
test "saved SEL entry chain requires a bounded declared traversal" {
  let first_request = b"\x28\x43\x00\x00\x00\x00\x00\xff"
  let next_request = b"\x28\x43\x00\x00\x17\x00\x00\xff"
  let row = b"\x21\x00\x02\x00\xf1\x53\x65\x20\x00\x04\x25\x31\x6f\x00\x00\x00"
  let other = b"\x17\x00\xf0" + Bytes::make(13, 0xa5)
  let end = b"\x2c\x43\x00\xff\xff"
  let first = (first_request, b"\x2c\x43\x00\x17\x00" + row)
  let last = (next_request, end + other)
  let entries = decode_saved_sel_entry_chain([first, last], same_log_and_batch=true)
  assert_eq(entries.map(entry => entry.record.raw), [row, other])
  assert_eq(entries.map(entry => entry.next_record_id), [Some(0x17), None])
  let single = (first_request, end + row)
  assert_eq(decode_saved_sel_entry_chain([single], same_log_and_batch=true).length(), 1)
  for (pairs, declared, reason) in [
    ([first, last], false, "declare that the SEL exchanges come from the same log and batch"),
    ([], true, "expected 1..4096 saved SEL entry pairs"),
    (Array::make(4097, single), true, "expected 1..4096 saved SEL entry pairs"),
    ([first, (next_request, b"\x2c\x43\x00\x21\x00" + other)], true, "saved SEL next ID refers to an earlier entry"),
  ] {
    try decode_saved_sel_entry_chain(pairs[:], same_log_and_batch=declared) catch {
      ProtocolError(message) => assert_eq(message, reason)
    } noraise {
      _ => fail("unexpected complete saved SEL chain")
    }
  }
}

///|
test "saved SEL entry rejects partial, mismatched and unsuccessful whole reads" {
  let raw = b"\x21\x00\x02\x00\x00\x00\x20\x20\x00\x04\x25\x31\x6f\x00\xff\xff"
  let request = b"\x28\x43\x00\x00\x21\x00\x00\xff"
  let end = b"\x2c\x43\x00\xff\xff"
  let reply = end + raw
  for
    item in [
      (
        request + b"\x00",
        reply,
        "expected a saved direct LUN-0 whole Get SEL Entry request",
      ),
      (
        b"\x28\x43\x00\x00\x21\x00\x00\x10", reply, "expected a saved direct LUN-0 whole Get SEL Entry request",
      ),
      (
        b"\x28\x43\x01\x00\x21\x00\x01\x0f", reply, "expected a saved direct LUN-0 whole Get SEL Entry request",
      ),
      (
        b"\x28\x43\x01\x00\x21\x00\x00\xff", reply, "expected a saved direct LUN-0 whole Get SEL Entry request",
      ),
      (
        b"\x28\x43\x00\x00\x22\x00\x00\xff", reply, "saved SEL record selector does not match the returned record",
      ),
      (
        b"\x28\x43\x00\x00\xff\xff\x00\xff",
        b"\x2c\x43\x00\x17\x00" + raw,
        "saved SEL record selector does not match the returned record",
      ),
      (
        b"\x28\x43\x00\x00\x00\x00\x00\xff",
        end + b"\x00\x00" + slice(raw, 2, 16),
        "saved SEL record selector does not match the returned record",
      ),
      (
        b"\x28\x43\x00\x00\x00\x00\x00\xff",
        end + b"\xff\xff" + slice(raw, 2, 16),
        "saved SEL record selector does not match the returned record",
      ),
      (
        request,
        b"\x2c\x43\x00\x21\x00" + raw,
        "saved SEL reply reports an invalid next record ID",
      ),
      (
        request,
        b"\x2c\x43\x00\x00\x00" + raw,
        "saved SEL reply reports an invalid next record ID",
      ),
      (
        request, b"\x2d\x43\x00", "saved Get SEL Entry reply header does not match",
      ),
      (request, b"\x2c\x43\x81", "Get SEL Entry failed (completion code 129)"),
      (
        request,
        end + slice(raw, 0, 15),
        "saved Get SEL Entry requires next ID and one complete 16-byte record",
      ),
      (request, reply + b"\x00", "saved Get SEL Entry reply exceeds 21 bytes"),
    ] {
    let (query, answer, expected) = item
    try decode_saved_sel_entry(query, answer) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("inconsistent saved SEL entry was accepted")
    }
  }
}
