///|
test "reported ACPI command codes stay separate from historical SEL offsets" {
  for raw in 0..<256 {
    let state = Response::{
      completion_code: 0,
      data: Bytes::from_array([raw.to_byte(), raw.to_byte()]),
    }.reported_acpi_power_state()
    assert_eq(
      (state.system_raw, state.device_raw),
      (raw.to_byte(), raw.to_byte()),
    )
    assert_eq(
      state.system_label() is Some(_),
      raw <= 0x0a || raw == 0x20 || raw == 0x21 || raw == 0x2a,
    )
    assert_eq(state.device_label() is Some(_), raw < 4 || raw == 0x2a)
  }
  let state = Response::{ completion_code: 0, data: b"\x21\x03", }.reported_acpi_power_state()
  assert_eq(state.system_label(), Some("System ACPI legacy off"))
  assert_eq(state.device_label(), Some("ACPI D3"))
}

///|
test "reported ACPI command checks completion before response length" {
  for data in [b"", b"\x00", b"\x00\x00\x00"] {
    try
      Response::{ completion_code: 0, data, }.reported_acpi_power_state()
    catch {
      ProtocolError(message) =>
        assert_eq(message, "Get ACPI Power State payload must contain 2 bytes")
    } noraise {
      _ => fail("incorrect ACPI payload length was accepted")
    }
  }
  try
    Response::{ completion_code: 0xc1, data: b"", }.reported_acpi_power_state()
  catch {
    ProtocolError(message) =>
      assert_eq(message, "Get ACPI Power State failed (completion code 193)")
  } noraise {
    _ => fail("reported data despite an unsuccessful command")
  }
}
