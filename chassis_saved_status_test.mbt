///|
test "saved POH differences preserve wide and equal counts" {
  let first = b"\x04\x0f\x00\x03\x01\x00\x00\x00"
  let second = b"\x04\x0f\x00\x03\x02\x00\x00\x80"
  let wide = @moonipmi.compare_saved_poh_counters(first, second, same_device_in_order=true)
  assert_eq(wide.first.count, 1U)
  assert_eq(wide.second.count, 0x80000002U)
  assert_eq(wide.outcome, Difference(counts=0x80000001U, counted_minutes=6442450947UL))
  let equal = @moonipmi.compare_saved_poh_counters(first, first, same_device_in_order=true)
  assert_eq(equal.outcome, Difference(counts=0U, counted_minutes=0UL))
}

///|
test "saved POH comparisons keep both readings when differences are unavailable" {
  let first = b"\x04\x0f\x00\x0f\x02\x01\x00\x00"
  let zero = b"\x04\x0f\x00\x00\x06\x01\x00\x00"
  for (a, b, declared, reason) in [
    (first, first, false, @moonipmi.PohComparisonOutcome::DeviceOrOrderUndeclared),
    (first, zero, true, ZeroMinutesPerCount),
    (zero, first, true, ZeroMinutesPerCount),
    (first, b"\x04\x0f\x00\x1e\x06\x01\x00\x00", true, DifferentMinutesPerCount),
    (first, b"\x04\x0f\x00\x0f\x01\x01\x00\x00", true, CountDecreased),
  ] {
    let pair = @moonipmi.compare_saved_poh_counters(a, b, same_device_in_order=declared)
    assert_eq(pair.first, @moonipmi.decode_saved_poh_counter(a))
    assert_eq(pair.second, @moonipmi.decode_saved_poh_counter(b))
    assert_eq(pair.outcome, reason)
  }
}

///|
test "saved restart causes preserve the code even without a standard description" {
  let watchdog = @moonipmi.decode_saved_restart_cause(b"\x04\x07\x00\x04\x00")
  assert_eq(watchdog.cause, 4)
  assert_eq(watchdog.description(), Some("watchdog expired"))
  let reserved = @moonipmi.decode_saved_restart_cause(b"\x04\x07\x00\x0d\x00")
  assert_eq(reserved.cause, 13)
  assert_eq(reserved.description(), None)
}

///|
test "saved power-on counter uses exact unsigned minutes" {
  let counter = @moonipmi.decode_saved_poh_counter(b"\x04\x0f\x00\x0f\x02\x01\x00\x00")
  assert_eq((counter.count, counter.minutes_per_count), (258U, 15))
  assert_eq(counter.total_minutes(), 3870UL)
  let wide = @moonipmi.decode_saved_poh_counter(b"\x04\x0f\x00\x03\x01\x00\x00\x80")
  assert_eq(wide.total_minutes(), 6442450947UL)
}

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
