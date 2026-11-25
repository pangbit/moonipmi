///|
test "host interface capability SSIF preserves transaction and version codes" {
  for mode in 0..<4 {
    let flags = ((mode << 6) | 0x3f).to_byte()
    let raw = Bytes::from_array([0xa5, flags, 0x41, 0x3f])
    let result = decode_host_interface_capabilities(Ssif, raw)
    guard result.detail is SsifDetail(spec) else { fail("expected SSIF detail") }
    assert_eq(result.raw, raw)
    assert_eq(spec.flags_raw, flags)
    assert_eq(spec.transaction_code(), mode.to_byte())
    assert_eq(spec.version_code(), 7)
    assert_true(spec.pec_advertised())
    assert_eq((spec.input_bytes, spec.output_bytes), (65, 63))
  }
}

///|
test "host interface capability KCS SMIC and BT preserve distinct limits" {
  for kind in [Kcs, Smic] {
    let raw = b"\x84\xf0\xff"
    let result = decode_host_interface_capabilities(kind, raw)
    guard result.detail is KcsSmicDetail(spec) else { fail("expected KCS or SMIC detail") }
    assert_eq(result.kind, kind)
    assert_eq(result.raw, raw)
    assert_eq(spec.flags_raw, 0xf0)
    assert_eq(spec.version_code(), 0)
    assert_eq(spec.input_limit_raw, 0xff)
  }
  let raw = b"\x02\xff\x80\x1e\x03"
  let result = decode_host_interface_capabilities(Bt, raw)
  guard result.detail is BtDetail(bt) else { fail("expected BT detail") }
  assert_eq(result.raw, raw)
  assert_eq((bt.outstanding, bt.input_length_limit, bt.output_length_limit, bt.response_seconds, bt.recommended_retries),
            (2, 255, 128, 30, 3))
}

///|
test "host interface capability validates layouts and does not decode failed replies" {
  for (interface, raw) in [
    (Ssif, b"\x00\x00\x20"), (Ssif, b"\x00\x00\x00\x20"),
    (Kcs, b"\x00\x00\x20\x20"), (Smic, b"\x00\x00\x00"),
    (Bt, b"\x00\xff\x80\x1e\x03"), (Bt, b"\x02\xff\x80\x1f\x03"),
    (Bt, b"\x02\xff\x80\x1e\x00"),
  ] {
    try decode_host_interface_capabilities(interface, raw) catch {
      ProtocolError(_) => ()
    } noraise {
      _ => fail("invalid host capability payload was accepted")
    }
  }
  try Response::{ completion_code: 0xc1, data: b"\x00\x00" }.host_interface_capabilities(Bt) catch {
    ProtocolError(message) => assert_eq(message, "Get BT Interface Capabilities failed (completion code 193)")
  } noraise {
    _ => fail("failed host capability reply was accepted")
  }
}
