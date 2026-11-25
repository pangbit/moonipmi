///|
test "boot lifecycle events use separate bounded offset tables" {
  let bases : Array[(Byte, Int32)] = [
    (0x1d, 8), (0x1e, 5), (0x1f, 11), (0x20, 6),
  ]
  for (kind, length) in bases {
    let source = presence_sensor(kind, 0x6f)
    for offset in 0..<16 {
      let prefix = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04"
      let body = Bytes::from_array([kind, 0x31, 0xef, (0xf0 | offset).to_byte(), 0x13, 0x15])
      guard decode_sel_record(prefix + body).event() is Some(event) else {
        fail("expected synthetic boot lifecycle event")
      }
      assert_eq(event.discrete_description() is Some(_), offset < length)
      assert_eq(event.discrete_description(), source.discrete_state_name(offset))
      assert_eq(event.event_data, Bytes::from_array([(0xf0 | offset).to_byte(), 0x13, 0x15]))
      assert_true(event.deassertion)
    }
    assert_eq(source.discrete_state_name(-1), None)
  }
  assert_eq(boot_event_description(0x1d, 3), Some("User requested network boot (PXE)"))
  assert_eq(boot_event_description(0x1e, 3), Some("Invalid boot sector reported"))
  assert_eq(boot_event_description(0x1f, 3), Some("Diagnostic boot completed"))
  assert_eq(boot_event_description(0x1f, 8), Some("Base OS or hypervisor installation completed"))
}

///|
test "OS stop lifecycle distinguishes still-powered stop and graceful power-down" {
  let labels = [
    "Critical OS stop during startup",
    "Critical OS stop during runtime",
    "Graceful OS stop; system stayed powered",
    "Graceful shutdown by the OS",
    "Soft shutdown initiated by platform event filtering",
    "Local agent did not complete the graceful shutdown request",
  ]
  for i, label in labels {
    assert_eq(boot_event_description(0x20, i), Some(label))
  }
  assert_eq(boot_event_description(0x20, 6), None)
  assert_eq(boot_event_description(0x21, 2), None)
  assert_eq(presence_sensor(0x20, 0x08).discrete_state_name(2), None)
}

///|
test "recorded restart decodes independent standard tags without masking invalid causes" {
  let header = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04\x1d\x31\xef"
  for second in 0..<4 {
    for third in 0..<4 {
      let tag = ((second << 6) | (third << 4) | 7).to_byte()
      let raw = header + Bytes::from_array([tag, 4, 0xa5])
      guard decode_sel_record(raw).event() is Some(event) else { fail("expected stored restart") }
      let detail = event.restart_context()
      assert_eq(detail is Some(_), second == 3 || third == 3)
      if detail is Some(detail) {
        assert_eq(detail.cause_raw, if second == 3 { Some(4) } else { None })
        assert_eq(detail.channel_raw, if third == 3 { Some(0xa5) } else { None })
        assert_eq(detail.cause_label(), if second == 3 { Some("watchdog expired") } else { None })
      }
    }
  }
  for cause in 0..<256 {
    let raw = header + Bytes::from_array([0xc7, cause.to_byte(), 0x05])
    guard decode_sel_record(raw).event().unwrap().restart_context() is Some(detail) else {
      fail("expected standard tag")
    }
    assert_eq(detail.cause_raw, Some(cause.to_byte()))
    assert_eq(detail.cause_label() is Some(_), cause < 12)
  }
  let event = decode_sel_record(header + b"\xf7\x04\x05").event().unwrap()
  assert_eq(SelEvent::{ ..event, revision: 3 }.restart_context(), None)
  assert_eq(SelEvent::{ ..event, sensor_type: 0x1e }.restart_context(), None)
  assert_eq(SelEvent::{ ..event, event_type: 0x08 }.restart_context(), None)
  assert_eq(SelEvent::{ ..event, event_data: b"\xf6\x04\x05" }.restart_context(), None)
}
