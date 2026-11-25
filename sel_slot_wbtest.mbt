///|
fn slot_report(sensor : Byte, rev : Byte, typ : Byte, first : Byte, second : Byte, third : Byte) -> SelEvent raise {
  let head = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00"
  let body = Bytes::from_array([rev, sensor, 0x31, typ, first, second, third])
  guard decode_sel_record(head + body).event() is Some(event) else {
    fail("expected synthetic Slot/Connector event")
  }
  event
}

///|
test "slot history decodes only its own known offsets and standard extension tags" {
  let sdr = presence_sensor(0x21, 0x6f)
  for offset in 0..<16 {
    let event = slot_report(0x21, 4, 0xef, (0xf0 | offset).to_byte(), 9, 0xff)
    assert_eq(event.discrete_description(), sdr.discrete_state_name(offset))
    assert_eq(event.slot_context() is Some(_), offset < 10)
    assert_eq(event.discrete_description() is Some(_), offset < 10)
    assert_true(event.deassertion)
  }
  for second_tag in 0..<4 {
    for third_tag in 0..<4 {
      let first = ((second_tag << 6) | (third_tag << 4) | 2).to_byte()
      let event = slot_report(0x21, 4, 0x6f, first, 9, 0xff)
      let typ : Byte? = if second_tag == 3 { Some(9) } else { None }
      let number : Byte? = if third_tag == 3 { Some(0xff) } else { None }
      if typ is None && number is None {
        assert_eq(event.slot_context(), None)
      } else {
        assert_eq(event.slot_context(), Some({ slot_type_code: typ, slot_number: number }))
      }
      assert_eq(event.event_data, Bytes::from_array([first, 9, 0xff]))
    }
  }
  assert_eq(slot_report(0x0d, 4, 0x6f, 0xf2, 9, 8).slot_context(), None)
  assert_eq(slot_report(0x21, 3, 0x6f, 0xf2, 9, 8).slot_context(), None)
  assert_eq(slot_report(0x21, 4, 0x08, 0xf2, 9, 8).slot_context(), None)
}

///|
test "slot history keeps every raw type value including reserved high bits" {
  for raw in 0..<256 {
    let code = raw.to_byte()
    let event = slot_report(0x21, 4, 0x6f, 0xc2, code, 0)
    guard event.slot_context() is Some(context) else {
      fail("expected a tagged type")
    }
    assert_eq(context.slot_type_code, Some(code))
    assert_eq(context.slot_type_label() is Some(_), raw < 12)
    assert_eq(context.slot_number, None)
  }
  assert_eq(SelSlotContext::{ slot_type_code: Some(9), slot_number: None }.slot_type_label(), Some("PCI Express"))
  assert_eq(SelSlotContext::{ slot_type_code: Some(11), slot_number: None }.slot_type_label(), Some("SATA or SAS"))
}
