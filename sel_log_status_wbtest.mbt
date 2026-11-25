///|
fn logged_fill_event(sensor : Byte, rev : Byte, event_type : Byte, data1 : Byte, raw_percent : Byte) -> SelEvent raise {
  let head = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00"
  let body = Bytes::from_array([rev, sensor, 0x31, event_type, data1, 0xab, raw_percent])
  guard decode_sel_record(head + body).event() is Some(event) else {
    fail("expected synthetic logging status event")
  }
  event
}

///|
test "logged SEL fill accepts a tagged percent and preserves its boundaries" {
  for percent in 0..<256 {
    let raw = percent.to_byte()
    let event = logged_fill_event(0x10, 4, 0xef, 0xf5, raw)
    let wanted = if percent <= 100 { Some(raw) } else { None }
    assert_eq(event.logged_sel_fill_percent(), wanted)
    assert_eq(event.event_data, Bytes::from_array([0xf5, 0xab, raw]))
  }
}

///|
test "logged SEL fill does not infer percentage from OEM flags or other event types" {
  for flags in [0x05, 0x15, 0x25, 0x34, 0x36] {
    assert_eq(logged_fill_event(0x10, 4, 0x6f, flags.to_byte(), 86).logged_sel_fill_percent(), None)
  }
  assert_eq(logged_fill_event(0x10, 3, 0x6f, 0x35, 86).logged_sel_fill_percent(), None)
  assert_eq(logged_fill_event(0x10, 4, 0x08, 0x35, 86).logged_sel_fill_percent(), None)
  assert_eq(logged_fill_event(0x0f, 4, 0x6f, 0x35, 86).logged_sel_fill_percent(), None)
  let labels = [
    "Correctable memory-error logging disabled",
    "Selected event type logging disabled",
    "Event log reset or cleared",
    "All event logging disabled",
    "Event log full",
    "Event log almost full",
    "Correctable machine-check logging disabled",
  ]
  let source = presence_sensor(0x10, 0x6f)
  for offset in 0..<16 {
    let event = logged_fill_event(0x10, 4, 0x6f, offset.to_byte(), 100)
    assert_eq(event.discrete_description(), labels.get(offset))
    assert_eq(source.discrete_state_name(offset), labels.get(offset))
  }
}

///|
test "machine-check logging scope distinguishes standard, absent and opaque qualifiers" {
  let number : Byte = 0xab
  let cases : Array[(Byte, Byte, SelMachineCheckLoggingScope?)] = [
    (0x06, 0x81, Some(AllProcessorSensors)),
    (0xc6, 0x80, Some(ProcessorEntityInstance(number))),
    (0xf6, 0, Some(ProcessorEntityInstance(number))),
    (0xf6, 0x80, Some(VendorProcessorNumber(number))),
    (0xf6, 0x81, Some(UnclassifiedProcessor(number~, qualifier_raw=0x81))),
    (0xe6, 0x80, Some(UnclassifiedProcessor(number~, qualifier_raw=0x80))),
    (0xd6, 0, Some(UnclassifiedProcessor(number~, qualifier_raw=0))),
    (0x86, 0x80, None),
    (0x46, 0, None),
    (0x36, 0x80, None),
    (0xf5, 0x80, None),
    (0xf7, 0, None),
  ]
  for (tag, raw, expected) in cases {
    let event = logged_fill_event(0x10, 4, 0xef, tag, raw)
    assert_eq(event.machine_check_logging_scope(), expected)
    assert_true(event.deassertion)
    assert_eq(event.event_data, Bytes::from_array([tag, number, raw]))
  }
  assert_eq(logged_fill_event(0x10, 3, 0x6f, 0xf6, 0).machine_check_logging_scope(), None)
  assert_eq(logged_fill_event(0x10, 4, 0x06, 0xf6, 0).machine_check_logging_scope(), None)
  assert_eq(logged_fill_event(0x07, 4, 0x6f, 0xf6, 0).machine_check_logging_scope(), None)
}
