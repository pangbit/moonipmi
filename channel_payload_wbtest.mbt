///|
test "channel payload support keeps reported mask classes separate" {
  for bits in 0..<4 {
    let raw = Bytes::from_array([(0x80 | bits).to_byte(), 0x18, 0x34, 0x12, 0x78, 0x56, 0xef, 0xcd])
    let support = Response::{ completion_code: 0, data: raw }.channel_payload_support()
    assert_eq(support.standard_mask, 0x1880 | bits)
    assert_eq(support.session_setup_mask, 0x1234)
    assert_eq(support.oem_mask, 0x5678)
    assert_eq(support.reserved_raw_mask, 0xcdef)
    assert_eq(support.raw, raw)
    assert_eq(support.ipmi_messaging_advertised(), (bits & 1) != 0)
    assert_eq(support.serial_over_lan_advertised(), (bits & 2) != 0)
  }
}

///|
test "channel payload support rejects invalid lengths and failed replies" {
  for length in [0, 7, 9] {
    try Response::{ completion_code: 0, data: Bytes::make(length, 0) }.channel_payload_support() catch {
      ProtocolError(message) => assert_eq(message, "Get Channel Payload Support payload must contain 8 bytes")
    } noraise {
      _ => fail("expected invalid payload support reply")
    }
  }
  try Response::{ completion_code: 0xc1, data: b"" }.channel_payload_support() catch {
    ProtocolError(message) => assert_eq(message, "Get Channel Payload Support failed (completion code 193)")
  } noraise {
    _ => fail("expected the failure completion")
  }
}

///|
test "channel payload format version validates both BCD digits" {
  for i in 0..<256 {
    let raw = i.to_byte()
    let major = i >> 4
    let minor = i & 15
    let reply = Response::{ completion_code: 0, data: Bytes::from_array([raw]) }
    try reply.channel_payload_version() catch {
      ProtocolError(message) => {
        assert_true(major > 9 || minor > 9)
        assert_eq(message, "channel payload format version is not valid BCD")
      }
    } noraise {
      result => {
        assert_true(major <= 9 && minor <= 9)
        assert_eq((result.major, result.minor, result.raw), (major, minor, raw))
      }
    }
  }
}
