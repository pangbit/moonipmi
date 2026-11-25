///|
fn system_report(sensor : Byte, rev : Byte, typ : Byte, tag : Byte, value : Byte) -> SelEvent raise {
  let head = b"\x10\x00\x02\x01\x00\x00\x00\x20\x00"
  let body = Bytes::from_array([rev, sensor, 0x31, typ, tag, value, 0xaa])
  guard decode_sel_record(head + body).event() is Some(event) else {
    fail("expected synthetic System Event")
  }
  event
}

///|
test "system history clock marks only tagged known clock and pair position" {
  for byte_ in 0..<256 {
    let value = byte_.to_byte()
    let event = system_report(0x12, 4, 0x6f, 0xc5, value)
    let mark = event.reported_clock_sync_marker()
    let valid = (byte_ & 0x7f) <= 1
    assert_eq(mark is Some(_), valid)
    if mark is Some(mark) {
      assert_eq(mark.clock, if (byte_ & 1) == 0 { SelLogClock } else { SdrRepositoryClock })
      assert_eq(mark.second_of_pair, byte_ >= 0x80)
    }
    assert_eq(event.timestamp, 1)
    assert_eq(event.event_data, Bytes::from_array([0xc5, value, 0xaa]))
  }
  for tag in [0x05, 0x45, 0x85, 0xc4, 0xc6] {
    assert_eq(system_report(0x12, 4, 0x6f, tag.to_byte(), 0).reported_clock_sync_marker(), None)
  }
  assert_eq(system_report(0x11, 4, 0x6f, 0xc5, 0).reported_clock_sync_marker(), None)
  assert_eq(system_report(0x12, 3, 0x6f, 0xc5, 0).reported_clock_sync_marker(), None)
  assert_eq(system_report(0x12, 4, 0x08, 0xc5, 0).reported_clock_sync_marker(), None)
}

///|
test "system history distinguishes known categories without claiming action results" {
  let sdr = presence_sensor(0x12, 0x6f)
  for offset in 0..<16 {
    let event = system_report(0x12, 4, 0xef, offset.to_byte(), 0)
    assert_eq(event.discrete_description(), sdr.discrete_state_name(offset))
    assert_eq(event.discrete_description() is Some(_), offset < 6)
    assert_true(event.deassertion)
  }
  assert_eq(sdr.discrete_state_name(4), Some("Platform event filtering prepared an action; outcome unknown"))
}

///|
test "system history preserves tagged auxiliary action and log codes independently" {
  let actions = [
    "entry added", "entry added without a standard IPMI mapping",
    "entry added alongside SEL entries (reported)", "log cleared", "log disabled", "log enabled",
  ]
  let logs : Array[SelAuxiliaryLog] = [MachineCheckLog, OemLogOne, OemLogTwo]
  for raw in 0..<256 {
    let byte_ = raw.to_byte()
    let event = system_report(0x12, 4, 0x6f, 0xc3, byte_)
    guard event.auxiliary_log_event() is Some(auxiliary) else {
      fail("expected standard tagged auxiliary action")
    }
    let action = raw >> 4
    let log = raw & 15
    assert_eq(auxiliary.action_code.to_int(), action)
    assert_eq(auxiliary.log_code.to_int(), log)
    assert_eq(auxiliary.action_label(), actions.get(action))
    assert_eq(auxiliary.log_kind(), logs.get(log))
    assert_eq(event.event_data, Bytes::from_array([0xc3, byte_, 0xaa]))
  }
  for tag in [0x03, 0x43, 0x83, 0xc2, 0xc4, 0xc5] {
    assert_eq(system_report(0x12, 4, 0x6f, tag.to_byte(), 0x20).auxiliary_log_event(), None)
  }
  assert_eq(system_report(0x11, 4, 0x6f, 0xc3, 0x20).auxiliary_log_event(), None)
  assert_eq(system_report(0x12, 3, 0x6f, 0xc3, 0x20).auxiliary_log_event(), None)
  assert_eq(system_report(0x12, 4, 0x08, 0xc3, 0x20).auxiliary_log_event(), None)
}

///|
test "system history PEF action mask preserves simultaneous and reserved bits" {
  let kinds : Array[SelPefPreparedAction] = [
    PefAlert,
    PefPowerOff,
    PefReset,
    PefPowerCycle,
    PefOemAction,
    PefDiagnosticInterrupt,
  ]
  for mask in 0..<256 {
    let byte_ = mask.to_byte()
    let event = system_report(0x12, 4, 0xef, 0xc4, byte_)
    guard event.prepared_pef_actions() is Some(history) else {
      fail("expected tagged PEF mask independently of event direction")
    }
    let expected : Array[SelPefPreparedAction] = []
    for bit, kind in kinds {
      if (mask >> bit) % 2 == 1 {
        expected.push(kind)
      }
    }
    assert_eq(history.raw, byte_)
    assert_eq(history.reserved_bits().to_int(), mask & 0xc0)
    assert_eq(history.prepared_actions(), expected)
    assert_true(event.deassertion)
    assert_eq(event.event_data, Bytes::from_array([0xc4, byte_, 0xaa]))
  }
  for tag in 0..<256 {
    let event = system_report(0x12, 4, 0x6f, tag.to_byte(), 0)
    assert_eq(event.prepared_pef_actions() is Some(_), (tag & 0xcf) == 0xc4)
  }
  assert_eq(
    system_report(0x11, 4, 0x6f, 0xc4, 0x01).prepared_pef_actions(),
    None,
  )
  assert_eq(
    system_report(0x12, 3, 0x6f, 0xc4, 0x01).prepared_pef_actions(),
    None,
  )
  assert_eq(
    system_report(0x12, 4, 0x08, 0xc4, 0x01).prepared_pef_actions(),
    None,
  )
}
