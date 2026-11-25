///|
test "saved SDR OEM envelope separates manufacturer bytes and vendor data" {
  let samples = [
    (b"\x57\x01\x00", ReportedOemManufacturer(343)),
    (b"\xfe\xff\x0f", ReportedOemManufacturer(0xffffe)),
    (b"\x00\x00\x00", UnspecifiedOemManufacturer),
    (b"\xff\xff\x0f", UnrecognizedOemManufacturer),
    (b"\x57\x01\x10", UnrecognizedOemManufacturer),
  ]
  for (header, id) in samples {
    let payload = b"\x01\x02\x00\xff\x05"
    let record = SdrRecord::{ record_id: 0x3333, record_type: 0xc0, data: header + payload }
    guard record.oem_envelope() is Some(result) else { fail("expected OEM envelope") }
    assert_eq(result.manufacturer, id)
    assert_eq(result.manufacturer_raw, header)
    assert_eq(result.vendor_payload, payload)
  }
}

///|
test "saved SDR OEM envelope bounds do not alter raw unsupported records" {
  for length in [2, 60] {
    let record = SdrRecord::{ record_id: 0, record_type: 0xc0, data: Bytes::make(length, 0) }
    try record.oem_envelope() catch {
      ProtocolError(message) => assert_eq(message, "SDR OEM envelope body must contain 3..59 bytes")
    } noraise {
      _ => fail("was not a valid C0h envelope size")
    }
    assert_eq(record.captured_bytes().length(), 5 + length)
  }
  let max = SdrRecord::{ record_id: 1, record_type: 0xc0, data: Bytes::make(59, 0) }
  assert_eq(max.oem_envelope().unwrap().vendor_payload.length(), 56)
  assert_eq(SdrRecord::{ ..max, record_type: 0xc1 }.oem_envelope(), None)
}
