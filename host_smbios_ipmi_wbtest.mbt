///|
fn type38_fixture(kind : Byte, revision : Byte, extra : Bytes, terminator~ : Bool = false) -> Bytes {
  let header : Array[Byte] = [
    38, (16 + extra.length()).to_byte(), 0x34, 0x12, kind, revision, 0x42, 0xff,
  ]
  Bytes::from_array(header) + b"\x01\x10\x32\x54\x76\x98\xba\xdc" + extra +
  (if terminator { b"\x00\x00" } else { b"" })
}

///|
test "saved SMBIOS IPMI record honors its formatted length and optional offsets" {
  let base = type38_fixture(1, 0x20, b"")
  let record = decode_host_smbios_ipmi(base)
  assert_eq(record.handle, 0x1234)
  assert_eq(record.interface_kind(), Some(Kcs))
  assert_eq(record.specification_revision(), Some((2, 0)))
  assert_eq(record.i2c_target_raw, 0x42)
  assert_eq(record.nv_storage_raw, 0xff)
  assert_eq(record.base_address_raw, b"\x01\x10\x32\x54\x76\x98\xba\xdc")
  assert_eq(record.io_space_declared(), Some(true))
  assert_eq(record.modifier_raw, None)
  assert_eq(record.interrupt_raw, None)
  assert_eq(record.interrupt_number(), None)
  assert_false(record.string_terminator_present)
  assert_eq(record.raw, base)
  let modifier_only = decode_host_smbios_ipmi(type38_fixture(2, 0x15, b"\x89", terminator=true))
  assert_true(modifier_only.string_terminator_present)
  assert_eq(modifier_only.register_spacing_bytes(), Some(2))
  assert_eq(modifier_only.interrupt_flags(), Some({ active_high: false, level_triggered: true }))
  assert_eq(modifier_only.interrupt_raw, None)
  let bmc = decode_host_smbios_ipmi(type38_fixture(3, 0x21, b"\x4b\x0e\x00\xde"))
  assert_eq(bmc.register_spacing_bytes(), Some(4))
  assert_eq(bmc.interrupt_flags(), Some({ active_high: true, level_triggered: true }))
  assert_eq(bmc.interrupt_number(), Some(0x0e))
  assert_eq(bmc.extension_raw, b"\x00\xde")
  let malformed_decl = decode_host_smbios_ipmi(type38_fixture(3, 0xf1, b"\xc3\x11"))
  assert_eq(malformed_decl.specification_revision(), None)
  assert_eq(malformed_decl.register_spacing_bytes(), None)
  assert_eq(malformed_decl.interrupt_raw, Some(0x11))
  assert_eq(malformed_decl.interrupt_flags(), None)
  assert_eq(malformed_decl.interrupt_number(), None)
  let ssif = decode_host_smbios_ipmi(type38_fixture(4, 0x20, b"\x4b\x00"))
  assert_eq(ssif.interface_kind(), Some(Ssif))
  assert_eq(ssif.io_space_declared(), None)
  assert_eq(ssif.register_spacing_bytes(), None)
  assert_eq(ssif.interrupt_flags(), None)
  assert_eq(ssif.interrupt_raw, Some(0))
}

///|
test "saved SMBIOS IPMI record rejects foreign types and extra data" {
  let base = type38_fixture(0, 0x20, b"")
  assert_eq(decode_host_smbios_ipmi(base).interface_kind(), None)
  for (raw, expected) in [
    (slice(base, 0, 15), "SMBIOS IPMI record must contain 16..257 bytes"),
    (b"\x2a" + slice(base, 1, 16), "expected SMBIOS IPMI Device Information type 38"),
    (b"\x26\x0f" + slice(base, 2, 16), "invalid SMBIOS IPMI formatted length"),
    (b"\x26\x12" + slice(base, 2, 16), "invalid SMBIOS IPMI formatted length"),
    (base + b"\x00", "unexpected data after the SMBIOS IPMI formatted area"),
    (base + b"\x00\x01", "unexpected data after the SMBIOS IPMI formatted area"),
    (base + b"\x00\x00" + base, "unexpected data after the SMBIOS IPMI formatted area"),
  ] {
    try decode_host_smbios_ipmi(raw) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("invalid Type 38 input was accepted")
    }
  }
}
