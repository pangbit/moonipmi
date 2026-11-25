///|
test "saved interface status keeps all KCS SMIC and BT flags independent" {
  let phases : Array[SavedKcsPhase] = [Idle, ReadPhase, WritePhase, ErrorPhase]
  for value in 0..<256 {
    let raw = value.to_byte()
    let bytes = Bytes::from_array([raw])
    let has = bit => ((value >> bit) & 1) != 0
    guard decode_saved_host_interface_status(Kcs, bytes) is KcsStatus(kcs) else {
      fail("expected KCS replay")
    }
    assert_eq(kcs.raw, raw)
    assert_eq(kcs.phase, phases[value / 64])
    assert_eq(kcs.last_reported_command_register, has(3))
    assert_eq(kcs.sms_attention, has(2))
    assert_eq(kcs.input_buffer_full, has(1))
    assert_eq(kcs.output_buffer_full, has(0))
    guard decode_saved_host_interface_status(Smic, bytes) is SmicFlags(smic) else {
      fail("expected SMIC replay")
    }
    assert_eq(smic.raw, raw)
    assert_eq(smic.receive_data_ready, has(7))
    assert_eq(smic.transmit_data_ready, has(6))
    assert_eq(smic.smi, has(4))
    assert_eq(smic.event_attention, has(3))
    assert_eq(smic.sms_attention, has(2))
    assert_eq(smic.busy, has(0))
    guard decode_saved_host_interface_status(Bt, bytes) is BtControl(bt) else {
      fail("expected BT replay")
    }
    assert_eq(bt.raw, raw)
    assert_eq(bt.bmc_busy, has(7))
    assert_eq(bt.host_busy, has(6))
    assert_eq(bt.sms_attention, has(4))
    assert_eq(bt.bmc_to_host_attention, has(3))
    assert_eq(bt.host_to_bmc_attention, has(2))
    assert_eq(bt.unexpected_readback_bits, (value % 4).to_byte())
  }
}

///|
test "saved interface status accepts only one byte of a known readback layout" {
  let cases : Array[(HostInterfaceKind, Bytes, String)] = [
    (Kcs, b"", "saved host interface status must contain one byte"),
    (Smic, b"\x00\x00", "saved host interface status must contain one byte"),
    (Bt, b"\x00\x00\x00", "saved host interface status must contain one byte"),
    (Ssif, b"\x00", "SSIF has no supported host status byte layout"),
  ]
  for tuple in cases {
    let (kind, bytes, expected) = tuple
    try decode_saved_host_interface_status(kind, bytes) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("unsupported saved byte layout accepted")
    }
  }
}
