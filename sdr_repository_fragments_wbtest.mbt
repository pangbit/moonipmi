///|
test "saved SDR repository fragments bind first and last selectors to concrete record headers" {
  let record = b"\x34\x12\x51\xc1\x04\x00\x55\xaa\xff"
  let head = slice(record, 0, 5)
  let tail = slice(record, 5, 9)
  let next = b"\x00\x86\x12"
  for reservation in [0, 0x3412] {
    let one = saved_sdr_pair(reservation, 0, 0, 5, next + head)
    let two = saved_sdr_pair(0x3412, 0x1234, 5, 4, next + tail)
    let result = decode_sdr_repository_fragment_capture(b"MRS1" + one + two)
    assert_eq(result.initial_selector, 0)
    assert_eq(result.record, decode_sdr_record(record))
    assert_eq(result.next_record_id, Some(0x1286))
  }
  let terminal = b"\x00\xff\xff"
  let last = saved_sdr_pair(0, 0xffff, 0, 255, terminal + record)
  let result = decode_sdr_repository_fragment_capture(b"MRS1" + last)
  assert_eq(result.initial_selector, 0xffff)
  assert_eq(result.next_record_id, None)
  assert_eq(result.record, decode_sdr_record(record))
  let size_260 = b"\x34\x12\x51\xc1\xff" + Bytes::make(255, 0x5a)
  let complete = saved_sdr_pair(0, 0x1234, 0, 255, terminal + size_260)
  assert_eq(decode_sdr_repository_fragment_capture(b"MRS1" + complete).record, decode_sdr_record(size_260))
}

///|
test "saved central repository clock preserves unsigned little-endian seconds" {
  assert_eq(decode_saved_sdr_repository_time(b"\x2c\x28\x00\x80\x00\x92\x65"), 1704067200U)
  assert_eq(decode_saved_sdr_repository_time(b"\x2c\x28\x00\x78\x56\x34\x92"), 0x92345678U)
  assert_eq(decode_saved_sdr_repository_time(b"\x2c\x28\x00\xff\xff\xff\xff"), 0xffffffffU)
}

///|
test "saved central repository info keeps all four free space states" {
  let header = b"\x2c\x20\x00\x51\x03\x01"
  let times = b"\x00\xf1\x53\x65\xff\xff\xff\xff"
  let cases : Array[(Bytes, SdrRepositoryFreeSpace)] = [
    (b"\x00\x00", Full),
    (b"\xfd\xff", ExactBytes(65533)),
    (b"\xfe\xff", AtLeastBytes(65534)),
    (b"\xff\xff", Unspecified),
  ]
  for (bytes, expected) in cases {
    let info = decode_saved_sdr_repository_info(header + bytes + times + b"\x80")
    assert_eq(info.record_count, 259)
    assert_eq(info.reported_free_space(), expected)
    assert_true(info.overflow_reported())
    assert_eq((info.last_addition, info.last_erase), (1700000000U, 0xffffffffU))
  }
  let no_overflow = decode_saved_sdr_repository_info(header + b"\x00\x00" + times + b"\x02")
  assert_false(no_overflow.overflow_reported())
}

///|
test "saved central repository count requires a common batch" {
  let record = b"\x07\x00\x51\xc1\x02\x33\x44"
  let single = b"MRS1" + saved_sdr_pair(0, 0, 0, 255, b"\x00\xff\xff" + record)
  let reply = b"\x2c\x20\x00\x51\x01\x00\xff\xff" + Bytes::make(9, 0)
  let result = compare_saved_sdr_repository_count(reply, [single], same_repository_and_batch=true)
  assert_eq(result.reported_count, 1)
  assert_eq(result.saved_count, 1)
  try compare_saved_sdr_repository_count(reply, [single], same_repository_and_batch=false) catch {
    ProtocolError(message) => assert_eq(message, "declare that the SDR captures come from the same repository and batch")
  } noraise {
    _ => fail("expected the comparison to require an explicit common batch")
  }
}

///|
test "saved central repository chain requires a declared batch and a reported end" {
  let first_row = b"\x31\x00\x51\xc1\x02\x11\x22"
  let last_row = b"\x07\x00\x51\xc1\x02\x33\x44"
  let next = b"\x00\x07\x00"
  let end = b"\x00\xff\xff"
  let first = b"MRS1" +
    saved_sdr_pair(0x1234, 0, 0, 5, next + slice(first_row, 0, 5)) +
    saved_sdr_pair(0x1234, 0x31, 5, 2, next + slice(first_row, 5, 7))
  let last = b"MRS1" + saved_sdr_pair(0, 7, 0, 255, end + last_row)
  let chain = decode_sdr_repository_capture_chain([first, last], same_repository_and_batch=true)
  assert_eq(chain.map(entry => entry.initial_selector), [0, 7])
  assert_eq(chain.map(entry => entry.record.captured_bytes()), [first_row, last_row])
  assert_eq(chain.map(entry => entry.next_record_id), [Some(7), None])
  let single = b"MRS1" + saved_sdr_pair(0, 0, 0, 255, end + last_row)
  let one = decode_sdr_repository_capture_chain([single], same_repository_and_batch=true)
  assert_eq(one.map(entry => entry.record.captured_bytes()), [last_row])
  for (files, declared, reason) in [
    ([first], true, "missing saved SDR repository record for next ID 7"),
    ([first, last], false, "declare that the SDR captures come from the same repository and batch"),
    ([single, last], true, "extra SDR repository capture after the end marker"),
  ] {
    try decode_sdr_repository_capture_chain(files[:], same_repository_and_batch=declared) catch {
      ProtocolError(message) => assert_eq(message, reason)
    } noraise {
      _ => fail("unexpected complete SDR repository chain")
    }
  }
}

///|
test "saved SDR repository fragments reject mixing selectors, leases and partial records" {
  let head = b"\x34\x12\x51\xc1\x04"
  let tail = b"\x00\x55\xaa\xff"
  let next = b"\x00\x86\x12"
  let first = saved_sdr_pair(0, 0, 0, 5, next + head)
  let first_reserved = saved_sdr_pair(0x3412, 0, 0, 5, next + head)
  let cont = saved_sdr_pair(0x3412, 0x1234, 5, 4, next + tail)
  let negative : Array[(Bytes, String)] = [
    (b"MDS1" + first, "expected a bounded MRS1 SDR repository capture"),
    (b"MRS1", "saved SDR repository capture is incomplete"),
    (b"MRS1\x00", "truncated MRS1 request pair"),
    (b"MRS1" + slice(first, 0, first.length() - 1), "invalid MRS1 reply length"),
    (b"MRS1" + saved_sdr_pair(0, 0, 0, 2, next + b"\x34\x12"), "first saved Get SDR reply must contain a complete header"),
    (b"MRS1" + saved_sdr_pair(0, 0xffff, 0, 255, next + head + tail), "saved SDR repository record selector does not match the header"),
    (b"MRS1" + saved_sdr_pair(0, 0x1235, 0, 255, next + head + tail), "saved SDR repository record selector does not match the header"),
    (b"MRS1" + saved_sdr_pair(0, 0, 0, 255, next + b"\x34\x12\x52\xc1\x04" + tail), "unsupported SDR record version"),
    (b"MRS1" + first, "saved SDR repository capture is incomplete"),
    (b"MRS1" + first + saved_sdr_pair(0x3412, 0, 5, 4, next + tail), "saved SDR repository continuation must select the concrete record ID"),
    (b"MRS1" + first + saved_sdr_pair(0, 0x1234, 5, 4, next + tail), "saved SDR repository continuation needs a consistent nonzero reservation"),
    (b"MRS1" + first_reserved + saved_sdr_pair(0x3512, 0x1234, 5, 4, next + tail), "saved SDR repository continuation needs a consistent nonzero reservation"),
    (b"MRS1" + first + saved_sdr_pair(0x3412, 0x1234, 5, 4, b"\x00\x87\x12" + tail), "saved SDR repository next-record ID changed"),
    (b"MRS1" + first + saved_sdr_pair(0x3412, 0x1234, 6, 4, next + tail), "saved SDR repository fragment offset does not continue the record"),
    (b"MRS1" + first + saved_sdr_pair(0x3412, 0x1234, 5, 255, next + tail), "invalid saved SDR repository request byte count"),
    (b"MRS1" + first + saved_sdr_pair(0x3412, 0x1234, 5, 4, b"\xc5"), "saved Get SDR failed (completion code 197)"),
    (b"MRS1" + first + saved_sdr_pair(0x3412, 0x1234, 5, 3, next + tail), "saved SDR repository fragment length does not match the request"),
    (b"MRS1" + first + saved_sdr_pair(0x3412, 0x1234, 5, 5, next + tail + b"\x00"), "saved SDR repository fragments exceed the declared record length"),
    (b"MRS1" + first + cont + cont, "unexpected data after the complete SDR repository record"),
    (b"MRS1" + saved_sdr_pair(0, 0x1234, 0, 255, next + head), "saved whole SDR repository reply is incomplete"),
  ]
  for item in negative {
    let (data, expected) = item
    try decode_sdr_repository_fragment_capture(data) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("inconsistent saved SDR repository fragments were accepted")
    }
  }
}
