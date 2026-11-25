///|
test "ACPI system history distinguishes reported unknown, reserved and device states" {
  let sdr = presence_sensor(0x22, 0x6f)
  let head = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04\x22\x31\xef"
  for offset in 0..<16 {
    let payload = Bytes::from_array([(0xf0 | offset).to_byte(), 0x10, 0x30])
    guard decode_sel_record(head + payload).event() is Some(event) else {
      fail("expected synthetic System ACPI event")
    }
    assert_eq(event.discrete_description(), sdr.discrete_state_name(offset))
    assert_eq(event.discrete_description() is Some(_), offset < 0x0d || offset == 0x0e)
    assert_eq(event.event_data, payload)
    assert_true(event.deassertion)
  }
  assert_eq(sdr.discrete_state_name(5), Some("System ACPI S5/G2 soft-off"))
  assert_eq(sdr.discrete_state_name(6), Some("System ACPI S4/S5 soft-off; exact state unspecified"))
  assert_eq(sdr.discrete_state_name(7), Some("System ACPI G3 mechanical off"))
  assert_eq(sdr.discrete_state_name(0x0e), Some("System ACPI state reported as unknown"))
  assert_eq(presence_sensor(0x22, 0x0c).discrete_state_name(3), Some("ACPI D3"))
}
