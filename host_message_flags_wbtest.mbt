///|
test "host message flags keep OEM bits separate from standard indications" {
  for i in 0..<256 {
    let raw = i.to_byte()
    let parsed = decode_host_message_flags(Bytes::from_array([raw]))
    assert_eq(parsed.raw, raw)
    assert_eq(parsed.receive_available(), (i & 1) != 0)
    assert_eq(parsed.event_buffer_full(), (i & 2) != 0)
    assert_eq(parsed.watchdog_pre_timeout(), (i & 8) != 0)
  }
}

///|
test "host message flags reject framing and unsuccessful responses" {
  for raw in [b"", b"\x00\x01"] {
    try decode_host_message_flags(raw) catch {
      ProtocolError(message) => assert_eq(message, "Get Message Flags payload must contain 1 byte")
    } noraise {
      _ => fail("expected a one-byte flags payload")
    }
  }
  try Response::{ completion_code: 0xc1, data: b"\xff" }.host_message_flags() catch {
    ProtocolError(message) => assert_eq(message, "Get Message Flags failed (completion code 193)")
  } noraise {
    _ => fail("returned flags for an unsuccessful command")
  }
}
