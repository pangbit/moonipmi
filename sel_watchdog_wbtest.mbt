///|
fn watchdog_report(sensor : Byte, rev : Byte, typ : Byte, data1 : Byte, detail : Byte) -> SelEvent raise {
  let head = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00"
  let body = Bytes::from_array([rev, sensor, 0x31, typ, data1, detail, 0x99])
  guard decode_sel_record(head + body).event() is Some(event) else {
    fail("expected synthetic Watchdog 2 record")
  }
  event
}

///|
test "watchdog history retains each timer and interrupt nibble independently" {
  for byte_ in 0..<256 {
    let value = byte_.to_byte()
    let event = watchdog_report(0x23, 4, 0x6f, 0xc8, value)
    guard event.watchdog2_context() is Some(context) else {
      fail("expected a standard tagged Watchdog 2 event")
    }
    let irq = byte_ >> 4
    let timer = byte_ & 15
    assert_eq((context.interrupt_code, context.timer_use_code), (irq.to_byte(), timer.to_byte()))
    assert_eq(context.interrupt_label() is Some(_), irq <= 3 || irq == 15)
    assert_eq(context.timer_use_label() is Some(_), (timer >= 1 && timer <= 5) || timer == 15)
    assert_eq(event.event_data, Bytes::from_array([0xc8, value, 0x99]))
  }
}

///|
test "watchdog history ignores untagged, OEM, foreign and reserved offsets" {
  for data1 in [0x08, 0x48, 0x88, 0xc4, 0xc7, 0xc9] {
    assert_eq(watchdog_report(0x23, 4, 0x6f, data1.to_byte(), 0x23).watchdog2_context(), None)
  }
  assert_eq(watchdog_report(0x23, 3, 0x6f, 0xc8, 0x23).watchdog2_context(), None)
  assert_eq(watchdog_report(0x22, 4, 0x6f, 0xc8, 0x23).watchdog2_context(), None)
  assert_eq(watchdog_report(0x23, 4, 0x08, 0xc8, 0x23).watchdog2_context(), None)
  let sdr = presence_sensor(0x23, 0x6f)
  for offset in 0..<16 {
    let event = watchdog_report(0x23, 4, 0xef, (0xc0 | offset).to_byte(), 0x23)
    assert_eq(event.discrete_description(), sdr.discrete_state_name(offset))
    assert_eq(event.discrete_description() is Some(_), offset < 4 || offset == 8)
  }
}
