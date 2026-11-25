///|
fn fru_signal_body(flags : Byte, threshold : Byte) -> Bytes {
  Bytes::make(17, 0) + Bytes::from_array([flags]) + Bytes::make(5, 0) +
  Bytes::from_array([threshold])
}

///|
test "FRU power signals decode a dual-role bit only when supported" {
  let header = b"\x01\x00\x00\x00\x00\x01\x00\xfe"
  for flags in 0..<256 {
    for threshold in [0, 1, 255] {
      let body = fru_signal_body(flags.to_byte(), threshold.to_byte())
      let inventory = decode_fru_inventory(header + guid_access_record(0, body, true))
      let signals = inventory.power_signals()
      assert_eq(signals.length(), 1)
      let signal = signals[0]
      assert_eq(signal.flags_raw.to_int(), flags)
      assert_eq(signal.threshold_raw.to_int(), threshold)
      assert_eq(signal.autoswitch_advertised(), (flags & 4) == 4)
      assert_eq(signal.power_factor_correction_advertised(), (flags & 2) == 2)
      if flags % 2 == 0 {
        assert_eq(signal.mode(), PowerSignalNotAdvertised)
      } else if threshold == 0 {
        assert_eq(signal.mode(), PowerSignalDigital(fails_when_asserted=(flags & 0x10) == 0))
      } else {
        assert_eq(signal.mode(), PowerSignalTachometer(pulses_per_rotation=1 + ((flags >> 4) & 1), lower_threshold_rps=threshold))
      }
    }
  }
}

///|
test "FRU power signals retain source order and reject a short selected record" {
  let header = b"\x01\x00\x00\x00\x00\x01\x00\xfe"
  let first = guid_access_record(0, fru_signal_body(1, 0), false)
  let other = guid_access_record(0xc0, b"\x01\x11", false)
  let second = guid_access_record(0, fru_signal_body(0x11, 1), false)
  let terminator = guid_access_record(0xc0, b"\x10", true)
  let inventory = decode_fru_inventory(header + first + other + second + first + terminator)
  assert_eq(inventory.power_signals().map(signal => signal.flags_raw), [1, 0x11, 1])
  assert_eq(decode_fru_inventory(header + terminator).power_signals(), [])
  let short = guid_access_record(0, Bytes::make(23, 0), true)
  try decode_fru_inventory(header + first + short).power_signals() catch {
    ProtocolError(message) => assert_eq(message, "invalid FRU Power Supply Information record length")
  } noraise {
    _ => fail("short FRU power record was accepted")
  }
}
