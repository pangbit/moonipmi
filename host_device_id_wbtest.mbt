///|
test "saved host Device ID checks the four fixed frame forms" {
  let payload = b"\x20\x81\x01\x02\x02\x00\x57\x01\x00\x34\x12"
  let aux = b"\x00\x12\xfe\xff"
  let rows : Array[(HostInterfaceKind, Bytes, Bytes, Byte?, Bytes)] = [
    (Kcs, b"\x18\x01", b"\x1c\x01\x00" + payload, None, payload),
    (Smic, b"\x18\x01", b"\x1c\x01\x00" + payload + aux, None, payload + aux),
    (Bt, b"\x03\x18\xfd\x01", b"\x0f\x1c\xfd\x01\x00" + payload, Some(0xfd), payload),
    (Ssif, b"\x02\x02\x18\x01", b"\x03\x0e\x1c\x01\x00" + payload, None, payload),
  ]
  for (kind, request, reply, sequence, data) in rows {
    let result = decode_host_device_id_exchange(kind, request, reply)
    assert_eq(result.kind, kind)
    assert_eq(result.bt_sequence, sequence)
    assert_eq(result.response_data, data)
    assert_eq(result.reported.device_id, 0x20)
    assert_eq(result.reported.product_id, 0x1234)
    assert_eq(result.reported.manufacturer_id, 0x0157U)
    assert_eq(result.reported.auxiliary_firmware, if kind is Smic { Some(aux) } else { None })
  }
}

///|
test "saved host Device ID refuses unsupported or mismatched frames and preserves errors" {
  let payload = b"\x20\x81\x01\x02\x02\x00\x57\x01\x00\x34\x12"
  let request = b"\x18\x01"
  let bt = b"\x03\x18\xfd\x01"
  let ssif = b"\x02\x02\x18\x01"
  let rows : Array[(HostInterfaceKind, Bytes, Bytes, String)] = [
    (Ssif, request, b"", "expected a saved single-part SSIF LUN-0 Get Device ID request"),
    (Ssif, b"\x06\x02\x18\x01", b"", "expected a saved single-part SSIF LUN-0 Get Device ID request"),
    (Ssif, ssif, b"\x03\x0f\x1c\x01\x00" + payload, "invalid SSIF Get Device ID block count"),
    (Ssif, ssif, b"\x03\x0e\x1c\x01\x00" + payload + b"\xaa", "invalid SSIF Get Device ID block count"),
    (Ssif, ssif, b"\x03\x20\x00\x01" + Bytes::make(30, 0), "expected a single-part SSIF Get Device ID reply block"),
    (Kcs, b"\x19\x01", b"", "expected a saved LUN-0 Get Device ID request"),
    (Smic, b"\x18\x02", b"", "expected a saved LUN-0 Get Device ID request"),
    (Kcs, request, b"\x1c\x01", "missing host Get Device ID response header"),
    (Kcs, request, Bytes::make(257, 0), "host Get Device ID response exceeds 256 bytes"),
    (Kcs, request, b"\x1d\x01\x00", "host Get Device ID response header does not match"),
    (Kcs, request, b"\x1c\x01\x00", "Get Device ID payload must contain 11 or 15 bytes"),
    (Bt, b"\x04\x18\xfd\x01", b"", "expected a saved BT LUN-0 Get Device ID request"),
    (Bt, bt, b"\x10\x1c\xfd\x01\x00" + payload, "invalid BT Get Device ID response length"),
    (Bt, bt, b"\x0f\x18\xfd\x01\x00" + payload, "BT Get Device ID response header does not match"),
    (Bt, bt, b"\x0f\x1c\xfd\x02\x00" + payload, "BT Get Device ID response header does not match"),
    (Bt, bt, b"\x0f\x1c\x7d\x01\x00" + payload, "BT Get Device ID response sequence does not match"),
    (Bt, bt, b"\x04\x1c\xfd\x01\xc1", "Get Device ID failed (completion code 193)"),
  ]
  for (kind, query, reply, expected) in rows {
    try decode_host_device_id_exchange(kind, query, reply) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("expected fixed request, response header and successful payload")
    }
  }
}
