///|
test "session audit categories stay historical and preserve direction and opaque bytes" {
  let kinds : Array[SelSessionAuditKind] = [
    AuditSessionStarted,
    AuditSessionEnded,
    AuditCredentialsRejected,
    AuditAccessDisabled,
  ]
  let labels = [
    "Session activation reported", "Session deactivation reported", "Invalid username or password reported",
    "Access disabled after invalid passwords (reported)",
  ]
  let sdr = presence_sensor(0x2a, 0x6f)
  for offset in 0..<16 {
    for flags in [0, 0x40, 0x80, 0xc0, 0xf0] {
      let tag = (flags | offset).to_byte()
      let event = system_report(0x2a, 4, 0xef, tag, 0x89)
      assert_eq(event.session_audit_kind(), kinds.get(offset))
      assert_eq(event.discrete_description(), labels.get(offset))
      assert_true(event.deassertion)
      assert_eq(event.event_data, Bytes::from_array([tag, 0x89, 0xaa]))
    }
    assert_eq(sdr.discrete_state_name(offset), None)
  }
  assert_eq(system_report(0x2a, 3, 0x6f, 1, 1).session_audit_kind(), None)
  assert_eq(system_report(0x2a, 4, 0x07, 2, 1).session_audit_kind(), None)
  assert_eq(system_report(0x29, 4, 0x6f, 2, 1).session_audit_kind(), None)
}
