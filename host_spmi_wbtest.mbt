///|
fn spmi_fixture(
  interface : Byte,
  flags : Byte,
  pci : Byte,
  signature_ok~ : Bool = true,
  declared_length~ : Byte = 65,
  revision~ : Byte = 5,
) -> Bytes {
  let raw : FixedArray[Byte] = FixedArray::make(65, 0)
  let signature = if signature_ok { b"SPMI" } else { b"NOT!" }
  for i in 0..<4 {
    raw[i] = signature[i]
  }
  raw[4] = declared_length
  raw[8] = revision
  raw[36] = interface
  raw[37] = 0xa1
  raw[38] = 1
  raw[39] = 0x50
  raw[40] = flags
  raw[41] = 0x2a
  raw[42] = 0x22
  raw[43] = pci
  let interrupt = b"\x98\xba\xdc\xfe"
  for i in 0..<4 {
    raw[44 + i] = interrupt[i]
    raw[60 + i] = (i + 1).to_byte()
  }
  raw[48] = 1
  raw[64] = 0x44
  raw[9] = checksum(raw[:])
  Bytes::from_array(raw[:])
}

///|
test "saved SPMI boot declarations preserve raw fields without assuming a route" {
  let bytes = spmi_fixture(1, 0x83, 0x81)
  let kcs = decode_host_spmi(bytes)
  assert_eq(kcs.raw, bytes)
  assert_eq(kcs.interface_kind(), Some(Kcs))
  assert_eq(kcs.specification_revision_raw, b"\x01\x50")
  assert_eq(kcs.interrupt_flags_raw, 0x83)
  assert_eq(kcs.gpe(), Some(0x2a))
  assert_eq(kcs.global_interrupt(), Some(0xfedcba98U))
  assert_eq(kcs.pci_locator_declared(), Some(true))
  assert_eq(kcs.gas_raw, b"\x01" + Bytes::make(11, 0))
  assert_eq(kcs.locator_raw, b"\x01\x02\x03\x04")
  for interface in [2, 3, 4, 0xfd] {
    let info = decode_host_spmi(spmi_fixture(interface.to_byte(), 1, 0))
    assert_eq(info.interface_kind(), match interface {
      2 => Some(Smic)
      3 => Some(Bt)
      4 => Some(Ssif)
      _ => None
    })
    assert_eq(info.gpe(), if interface < 4 { Some(0x2a) } else { None })
    assert_eq(info.global_interrupt(), None)
    assert_eq(info.global_interrupt_raw, 0xfedcba98U)
    assert_eq(info.pci_locator_declared(), if interface == 0xfd { None } else { Some(false) })
  }
  assert_eq(decode_host_spmi(spmi_fixture(4, 0, 1)).pci_locator_declared(), None)
}

///|
test "saved SPMI decoder requires correct framing and checksum" {
  let rows = [
    (b"", "SPMI table must contain 65 bytes"),
    (spmi_fixture(1, 0, 0, signature_ok=false), "expected ACPI SPMI signature"),
    (spmi_fixture(1, 0, 0, declared_length=64), "incorrect SPMI declared length"),
    (spmi_fixture(1, 0, 0, revision=4), "expected ACPI SPMI revision 5"),
    (slice(spmi_fixture(1, 0, 0), 0, 64) + b"\x00", "invalid SPMI table checksum"),
  ]
  for (fixture, expected) in rows {
    try decode_host_spmi(fixture) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("invalid saved SPMI accepted")
    }
  }
}
