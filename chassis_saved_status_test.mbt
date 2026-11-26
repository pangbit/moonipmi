///|
test "saved chassis power keeps the reading independent of events and policy" {
  let status = @moonipmi.decode_saved_chassis_power_status(b"\x04\x01\x00\x21\x01\x00")
  assert_true(status.power_on)
  assert_eq(status.last_power_events, [AcFailed])
  assert_eq(status.restore_policy, 1)
  let off = @moonipmi.decode_saved_chassis_power_status(b"\x04\x01\x00\x40\x08\x00\x00")
  assert_false(off.power_on)
  assert_eq(off.last_power_events, [FaultShutdown])
  assert_eq(off.restore_policy, 2)
}

///|
test "saved chassis power groups other reported events and preserves unknown policy" {
  let status = @moonipmi.decode_saved_chassis_power_status(b"\x04\x01\x00\x60\x1e\x00")
  assert_eq(status.last_power_events, [OverloadShutdown, FaultShutdown, OtherReported])
  assert_eq(status.restore_policy, 3)
  let clear = @moonipmi.decode_saved_chassis_power_status(b"\x04\x01\x00\x00\x00\x00")
  assert_eq(clear.last_power_events, [])
}
