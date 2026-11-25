///|
test "saved host self-test keeps the stored result separate from completion" {
  let codes : Array[(Byte, SelfTestStatus)] = [
    (0x55, Passed), (0x56, NotImplemented), (0x57, Corrupted),
    (0x58, FatalError), (0xff, Reserved), (0x62, DeviceSpecific),
  ]
  for item in codes {
    let (code, status) = item
    let reply = b"\x1c\x04\x00" + Bytes::from_array([code, 0xad])
    let result = decode_saved_self_test(b"\x18\x04", reply)
    assert_eq(result.code, code.to_int())
    assert_eq(result.detail, 0xad)
    assert_eq(result.status(), status)
    assert_eq(result.corruption_flags(), if code == 0x57 { Some(0xad) } else { None })
  }
}

///|
test "saved host self-test rejects bad headers and lengths without interpreting partial records" {
  let request = b"\x18\x04"
  let reply = b"\x1c\x04\x00\x55\x00"
  for row in [
    (b"\x18\x03", reply, "expected a saved direct LUN-0 Get Self Test Results request"),
    (request + b"\x00", reply, "expected a saved direct LUN-0 Get Self Test Results request"),
    (request, b"\x1d\x04\x00\x55\x00", "saved Get Self Test Results reply header does not match"),
    (request, b"\x1c\x04\xc1", "Get Self Test Results failed (completion code 193)"),
    (request, b"\x1c\x04\x00\x55", "Self Test Results must contain 2 bytes"),
    (request, reply + b"\x00", "saved Get Self Test Results reply exceeds five bytes"),
  ] {
    let (query, answer, expected) = row
    try decode_saved_self_test(query, answer) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("invalid saved self-test report accepted")
    }
  }
}
