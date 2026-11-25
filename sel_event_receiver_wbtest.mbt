///|
test "reported event receiver distinguishes FF disabled and malformed destination codes" {
  for address in 0..<256 {
    for lun in [0, 1, 2, 3, 4, 0x82, 0xff] {
      let raw = Bytes::from_array([address.to_byte(), lun.to_byte()])
      let result = Response::{ completion_code: 0, data: raw }.reported_event_receiver()
      assert_eq(result.address_raw, address.to_byte())
      assert_eq(result.lun_raw, lun.to_byte())
      let expected = if address == 255 {
        GenerationDisabled
      } else if (address & 1) != 0 || lun > 3 {
        ReceiverUnrecognized
      } else {
        ReceiverDeclared((address >> 1).to_byte(), lun.to_byte())
      }
      assert_eq(result.setting(), expected)
    }
  }
}

///|
test "reported event receiver honors failure before reply fields" {
  for data in [b"", b"\x20", b"\x20\x00\xff"] {
    try Response::{ completion_code: 0, data }.reported_event_receiver() catch {
      ProtocolError(message) => assert_eq(message, "Get Event Receiver payload must contain 2 bytes")
    } noraise {
      _ => fail("unframed event receiver reply")
    }
  }
  try Response::{ completion_code: 0xc1, data: b"" }.reported_event_receiver() catch {
    ProtocolError(message) => assert_eq(message, "Get Event Receiver failed (completion code 193)")
  } noraise {
    _ => fail("expected original event receiver completion")
  }
}
