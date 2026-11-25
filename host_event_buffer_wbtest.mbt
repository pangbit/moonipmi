///|
test "host event buffer does not interpret reserved IDs as saved SEL entries" {
  let event = b"\x02\x00\x00\x00\x20\x20\x00\x04\x25\x31\x6f\x00\xff\xff"
  for (prefix, id) in [(b"\xff\xff", None), (b"\x00\x00", None), (b"\xfe\xff", Some(65534))] {
    let raw = prefix + event
    let record = decode_host_buffered_event(raw)
    assert_eq(record.reported_sel_id(), id)
    assert_eq(record.record.raw, raw)
    assert_eq(record.record.event().map(row => row.sensor_type), Some(0x25))
  }
}

///|
test "host event buffer distinguishes no event, malformed body and command errors" {
  assert_eq(Response::{ completion_code: 0x80, data: b"" }.host_buffered_event(), None)
  for (completion, data, expected) in [
    (0x80, b"\x00", "Read Event Message Buffer empty completion has a payload"),
    (0xc1, b"", "Read Event Message Buffer failed (completion code 193)"),
    (0, b"\x00", "SEL record must contain 16 bytes"),
  ] {
    try Response::{ completion_code: completion, data }.host_buffered_event() catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("expected malformed or unsuccessful buffer response")
    }
  }
}
