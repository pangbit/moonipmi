///|
fn version_report(sensor : Byte, rev : Byte, typ : Byte, first : Byte, detail : Byte) -> SelEvent raise {
  let head = b"\x10\x00\x02\x01\x00\x00\x00\x20\x00"
  let body = Bytes::from_array([rev, sensor, 0x31, typ, first, detail, 0xaa])
  guard decode_sel_record(head + body).event() is Some(event) else {
    fail("expected synthetic version change")
  }
  event
}

///|
test "version history interprets direction only for change result offsets" {
  let sdr = presence_sensor(0x2b, 0x6f)
  for typ in [0x6f, 0xef] {
    for offset in 0..<16 {
      for tag in 0..<4 {
        let first = ((tag << 6) | offset).to_byte()
        let event = version_report(0x2b, 4, typ.to_byte(), first, 0x15)
        let result = event.version_change_context()
        assert_eq(event.discrete_description(), sdr.discrete_state_name(offset))
        assert_eq(result is Some(_), offset < 8)
        if result is Some(result) {
          assert_eq(result.successful, if offset >= 6 { Some(typ == 0x6f) } else { None })
          assert_eq(result.change_type_code, if tag == 3 { Some(0x15) } else { None })
        }
      }
    }
  }
}

///|
test "version history retains unknown explicitly tagged change type bytes" {
  for i in 0..<256 {
    let code = i.to_byte()
    let event = version_report(0x2b, 4, 0x6f, 0xc1, code)
    guard event.version_change_context() is Some(context) else {
      fail("expected version change context")
    }
    assert_eq(context.change_type_code, Some(code))
    assert_eq(context.change_type_label() is Some(_), i < 24)
    assert_eq(event.event_data, Bytes::from_array([0xc1, code, 0xaa]))
  }
  assert_eq(version_report(0x2b, 4, 0x08, 0xc6, 0x15).version_change_context(), None)
  assert_eq(version_report(0x28, 4, 0x6f, 0xc6, 0x15).version_change_context(), None)
  assert_eq(version_report(0x2b, 3, 0x6f, 0xc6, 0x15).version_change_context(), None)
}
