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
fn saved_device_sdr_inventory_fixture() -> (Bytes, Bytes, Array[Bytes]) {
  let locator = b"\x01\x00\x51\x11\x18\x20\x0a\x80\x00\x00\x10\x00\x0a\x01\x00\xcdPSU inventory"
  let sensor = b"\x02\x00\x51\x02\x29\x20\x00\x31\x0a\x01\x63\x40\x25\x6f\x07\x00\x07\x00\x07\x00\xc0" +
    Bytes::make(10, 0) + b"\xcePSU 1 presence"
  let first = b"MDS1" + saved_sdr_pair(0, 0, 0, 255, b"\x00\x02\x00" + locator)
  let last = b"MDS1" + saved_sdr_pair(0, 2, 0, 255, b"\x00\xff\xff" + sensor)
  (first, last, [locator, sensor])
}

///|
test "an explicitly scoped saved Device SDR chain follows recorded selectors" {
  let (first, last, originals) = saved_device_sdr_inventory_fixture()
  let chain = decode_device_sdr_capture_chain([first, last], same_device_and_batch=true)
  assert_eq(chain.map(entry => entry.record.captured_bytes()), originals)
  assert_eq(chain.map(entry => entry.next_record_id), [Some(2), None])
  for (files, declared, message) in [
    ([first, last], false, "declare that the Device SDR captures come from the same device and batch"),
    ([first], true, "missing saved Device SDR for next record ID 2"),
    ([last, first], true, "saved Device SDR request does not match the expected selector"),
    ([first, last, last], true, "extra Device SDR capture after the end marker"),
  ] {
    try decode_device_sdr_capture_chain(files[:], same_device_and_batch=declared) catch {
      ProtocolError(reason) => assert_eq(reason, message)
    } noraise {
      _ => fail("expected an error for the supplied capture set")
    }
  }
}

///|
test "saved Device SDR chain counts use complete records and a declared batch" {
  let (first, last, _) = saved_device_sdr_inventory_fixture()
  let two = Response::{ completion_code: 0, data: b"\x02\x01", }
  let three = Response::{ completion_code: 0, data: b"\x03\x01", }
  for
    (response, expected_count, expected_match) in [
      (two, 2, true),
      (three, 3, false),
    ] {
    let info = response.device_sdr_info(DeviceRecords)
    let result = info.compare_chain_count(
      [first, last],
      same_device_and_batch=true,
    )
    assert_eq(result.reported_count.to_int(), expected_count)
    assert_eq(result.saved_count, 2)
    assert_eq(result.matches(), expected_match)
  }
  let one = Response::{ completion_code: 0, data: b"\x01\x01", }
  for
    (info, files, declared, reason) in [
      (
        two.device_sdr_info(LocalLunSensors),
        [first, last],
        true,
        "Device SDR chain count comparison requires a device record count",
      ),
      (
        two.device_sdr_info(DeviceRecords),
        [first, last],
        false,
        "declare that the Device SDR captures come from the same device and batch",
      ),
      (
        one.device_sdr_info(DeviceRecords),
        [first],
        true,
        "missing saved Device SDR for next record ID 2",
      ),
    ] {
    try
      info.compare_chain_count(files[:], same_device_and_batch=declared)
    catch {
      ProtocolError(message) => assert_eq(message, reason)
    } noraise {
      _ => fail("unexpected comparison for the supplied report and captures")
    }
  }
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
