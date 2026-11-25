///|
test "legacy SDR channel record preserves restricted channel zero and raw flags" {
  let raw = b"\x34\x12\x01\x14\x0b\xa1\xb4\x75\x46\x1c\x00\xf0\x5f\x60\xff\xaa"
  let result = decode_sdr_legacy_channel_info(raw)
  assert_eq(result.raw, raw)
  assert_eq(result.record_id, 0x1234)
  assert_eq(result.channels.length(), 8)
  assert_eq(result.channels[0].protocol_label(), Some("IPMB"))
  assert_eq(result.channels[0].receive_lun(), Some(2))
  assert_eq(result.channels[1].protocol_label(), Some("SMBus 1.0 Host"))
  assert_eq(result.channels[1].receive_lun(), Some(3))
  assert_eq(result.channels[1].transmit_advertised(), Some(true))
  assert_eq(result.channels[2].receive_lun(), None)
  assert_eq(result.channels[2].transmit_advertised(), Some(false))
  assert_eq(result.channels[3].protocol_label(), None)
  assert_eq(result.channels[3].transmit_advertised(), None)
  assert_eq(result.channels[5].protocol_label(), Some("not present"))
  assert_eq(result.channels[6].transmit_advertised(), None)
  assert_eq(result.channels[7].receive_lun(), None)
  assert_eq(result.channels[7].protocol_label(), Some("OEM protocol (opaque)"))
  assert_eq((result.messaging_interrupt_raw, result.event_buffer_interrupt_raw, result.reserved_raw), (0x60, 0xff, 0xaa))
  let bad = b"\x34\x12\x01\x14\x0b\x81" + slice(raw, 6, 16)
  let channel = decode_sdr_legacy_channel_info(bad).channels[0]
  assert_eq(channel.raw, 0x81)
  assert_eq(channel.protocol_label(), None)
}

///|
test "legacy SDR channel record stays separate from the normal version 51 parser" {
  let raw = b"\x01\x00\x01\x14\x0b" + Bytes::make(11, 0)
  try decode_sdr_capture(raw) catch {
    ProtocolError(message) => assert_eq(message, "unsupported SDR record version")
  } noraise {
    _ => fail("legacy channel record incorrectly accepted as a current SDR")
  }
  for prefix in [b"\x01\x00\x51\x14\x0b", b"\x01\x00\x01\x02\x0b", b"\x01\x00\x01\x14\x0a"] {
    try decode_sdr_legacy_channel_info(prefix + Bytes::make(11, 0)) catch {
      ProtocolError(message) => assert_eq(message, "legacy SDR channel record requires version 01h, type 14h and length 11")
    } noraise {
      _ => fail("legacy decoder guessed invalid framing")
    }
  }
}
