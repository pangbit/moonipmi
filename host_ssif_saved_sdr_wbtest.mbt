///|
fn saved_ssif_sdr_blocks(logical : Bytes) -> Bytes {
  let start = b"\x03\x20\x00\x01" + slice(logical, 0, 30)
  let output = start.to_array()
  let mut at = 30
  let mut middle = 0
  while logical.length() - at > 31 {
    append(output, Bytes::from_array([0x09, 0x20, middle.to_byte()]) + slice(logical, at, at + 31))
    middle += 1
    at += 31
  }
  append(output, Bytes::from_array([0x09, (logical.length() - at + 1).to_byte(), 0xff]) + slice(logical, at, logical.length()))
  Bytes::from_array(output)
}

///|
fn saved_ssif_sdr_reply(body_bytes : Int32, end~ : Bool = false) -> Bytes {
  let head = if end { b"\x2c\x23\x00\xff\xff" } else { b"\x2c\x23\x00\x86\x12" }
  head + b"\x34\x12\x51\xc1" + Bytes::from_array([body_bytes.to_byte()]) + Bytes::make(body_bytes, 0x52)
}

///|
test "saved single-part SSIF Get SDR returns one complete matching record" {
  let record = saved_slot_locator()
  let reply = b"\x03\x17\x2c\x23\x00\xff\xff" + record
  for selector in [0, 1, 0xffff] {
    let request = b"\x02\x08\x28\x23\x00\x00" +
      Bytes::from_array([selector.to_byte(), (selector >> 8).to_byte()]) + b"\x00\xff"
    let result = decode_saved_ssif_sdr_record(request, reply)
    assert_eq(result.initial_selector, selector)
    assert_eq(result.record, decode_sdr_record(record))
    assert_eq(result.next_record_id, None)
  }
  let full_block = b"\x03\x20" + saved_ssif_sdr_reply(22)
  let result = decode_saved_ssif_sdr_record(b"\x02\x08\x28\x23\x00\x00\x34\x12\x00\xff", full_block)
  assert_eq(result.next_record_id, Some(0x1286))
  assert_eq(result.record.data, Bytes::make(22, 0x52))
}

///|
test "saved SSIF repository SDR validates multipart sizes and concrete selectors" {
  let request = b"\x02\x08\x28\x23\x00\x00\x00\x00\x00\xff"
  for size in [23, 51, 52, 83, 245] {
    let logical = saved_ssif_sdr_reply(size)
    let result = decode_saved_ssif_sdr_record(request, saved_ssif_sdr_blocks(logical))
    assert_eq(result.initial_selector, 0)
    assert_eq(result.next_record_id, Some(0x1286))
    assert_eq(result.record.record_id, 0x1234)
    assert_eq(result.record.record_type, 0xc1)
    assert_eq(result.record.data, Bytes::make(size, 0x52))
  }
  let end = saved_ssif_sdr_blocks(saved_ssif_sdr_reply(23, end=true))
  let last = decode_saved_ssif_sdr_record(b"\x02\x08\x28\x23\x00\x00\xff\xff\x00\xff", end)
  assert_eq(last.initial_selector, 0xffff)
  assert_eq(last.next_record_id, None)
  let concrete = decode_saved_ssif_sdr_record(b"\x02\x08\x28\x23\x00\x00\x34\x12\x00\xff", end)
  assert_eq(concrete.initial_selector, 0x1234)
  assert_eq(concrete.record, last.record)
}

///|
test "saved SSIF repository SDR refuses incomplete and inconsistent block captures" {
  let request = b"\x02\x08\x28\x23\x00\x00\x34\x12\x00\xff"
  let last_request = b"\x02\x08\x28\x23\x00\x00\xff\xff\x00\xff"
  let good = saved_ssif_sdr_blocks(saved_ssif_sdr_reply(52))
  let first = slice(good, 0, 34)
  let bad_record_shape = b"\x2c\x23\x00\x86\x12\x34\x12\x51\xc1\x16" + Bytes::make(23, 0x52)
  let first_header = b"\x03\x20\x00\x01"
  for item in [
    (request, b"\x03\x03\x2c\x23\xc0", "Get SDR failed (completion code 192)"),
    (request, b"\x03\x20\x2c\x23\xcb" + Bytes::make(29, 0), "Get SDR failed (completion code 203)"),
    (request, b"\x03\x04\x2c\x23\xcb", "invalid saved SSIF multipart read start"),
    (request, b"\x03\x03\x2d\x23\xcb", "invalid saved SSIF multipart read start"),
    (request, b"", "invalid saved SSIF multipart read start"),
    (request, b"\x03\x03\x2c\x23\x00", "saved SSIF Get SDR reply is missing the next record ID"),
    (request, b"\x03\x17\x2c\x23\x00\xff\xff" + saved_slot_locator(), "saved SSIF Get SDR record selector does not match the reply"),
    (request, b"\x03\x0a\x2c\x23\x00\xff\xff\x34\x12\x51\x11\x0d", "SDR record length mismatch"),
    (request + b"\x00", good, "expected one saved SSIF whole repository Get SDR request block"),
    (request, b"\x03\x20\x01\x00" + slice(good, 4, good.length()), "invalid saved SSIF multipart read start"),
    (request, first_header + b"\x2d" + slice(good, 5, good.length()), "saved SSIF Get SDR reply header does not match"),
    (request, first, "saved SSIF multipart read is incomplete"),
    (request, first + b"\x09\x03\xff\x52\x52", "saved SSIF multipart read is incomplete"),
    (request, first + b"\x0a\x01\x00", "expected a saved SSIF read continuation block"),
    (request, first + b"\x09\x20\x00", "invalid saved SSIF read block length"),
    (request, first + b"\x09\x20\x01" + slice(good, 37, good.length()), "saved SSIF middle block has wrong size or sequence"),
    (request, first + b"\x09\x02\x00\x52", "saved SSIF middle block has wrong size or sequence"),
    (request, good + b"\x00", "unexpected data after saved SSIF read end"),
    (request, saved_ssif_sdr_blocks(saved_ssif_sdr_reply(246)), "saved SSIF response exceeds 255 logical bytes"),
    (request, first_header + b"\x2c\x23\xca" + slice(good, 7, good.length()), "Get SDR failed (completion code 202)"),
    (request, saved_ssif_sdr_blocks(bad_record_shape), "SDR record length mismatch"),
    (last_request, good, "saved SSIF Get SDR record selector does not match the reply"),
  ] {
    let (sent, response, expected) = item
    try decode_saved_ssif_sdr_record(sent, response) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("inconsistent saved SSIF record accepted")
    }
  }
}
