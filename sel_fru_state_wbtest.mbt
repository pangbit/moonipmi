///|
fn fru_state_report(sensor : Byte, rev : Byte, typ : Byte, first : Byte, second : Byte) -> SelEvent raise {
  let head = b"\x10\x00\x02\x01\x00\x00\x00\x20\x00"
  let body = Bytes::from_array([rev, sensor, 0x31, typ, first, second, 0xaa])
  guard decode_sel_record(head + body).event() is Some(event) else {
    fail("expected synthetic FRU State event")
  }
  event
}

///|
test "FRU state history keeps current, previous and cause codes distinct" {
  let sdr = presence_sensor(0x2c, 0x6f)
  for offset in 0..<16 {
    let reported = fru_state_report(0x2c, 4, 0xef, (0xc0 | offset).to_byte(), 0xf1)
    assert_eq(reported.discrete_description(), sdr.discrete_state_name(offset))
    assert_eq(reported.discrete_description() is Some(_), offset < 8)
    assert_eq(reported.fru_state_context() is Some(_), offset < 8)
    assert_true(reported.deassertion)
  }
  for byte_ in 0..<256 {
    let detail = byte_.to_byte()
    let event = fru_state_report(0x2c, 4, 0x6f, 0xc4, detail)
    guard event.fru_state_context() is Some(context) else {
      fail("expected tagged FRU State extension")
    }
    let prev = byte_ & 15
    let cause = byte_ >> 4
    assert_eq((context.state_code, context.previous_state_code, context.cause_code), (4, prev.to_byte(), cause.to_byte()))
    assert_eq(context.previous_state_label() is Some(_), prev < 8 && prev != 4)
    assert_eq(context.cause_label() is Some(_), cause <= 10 || cause == 15)
    assert_eq(event.event_data, Bytes::from_array([0xc4, detail, 0xaa]))
  }
}

///|
test "FRU state history does not decode absent, OEM or foreign extension layouts" {
  for first in [4, 0x44, 0x84, 0xc8, 0xcb] {
    assert_eq(fru_state_report(0x2c, 4, 0x6f, first.to_byte(), 0x73).fru_state_context(), None)
  }
  assert_eq(fru_state_report(0x25, 4, 0x6f, 0xc4, 0x71).fru_state_context(), None)
  assert_eq(fru_state_report(0x2c, 3, 0x6f, 0xc4, 0x71).fru_state_context(), None)
  assert_eq(fru_state_report(0x2c, 4, 0x08, 0xc4, 0x71).fru_state_context(), None)
}
