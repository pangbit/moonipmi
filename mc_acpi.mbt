///|
/// ACPI settings reported by a management controller, not measured power.
/// Reserved or unknown wire codes remain available as the original bytes.
#derive(Eq, @debug.Debug)
pub struct ReportedAcpiPowerState {
  system_raw : Byte
  device_raw : Byte
}

///|
pub extend ReportedAcpiPowerState with Eq::{equal, not_equal}

///|
pub extend ReportedAcpiPowerState with @debug.Debug::{to_repr}

///|
pub fn ReportedAcpiPowerState::system_label(self : ReportedAcpiPowerState) -> String? {
  // Table 20-8 uses different codes from the SEL table for these three
  // cases. Never mask off a reserved high bit or treat it as a known code.
  let offset = match self.system_raw {
    code if code <= 0x0a => code.to_int()
    0x20 => 0x0b
    0x21 => 0x0c
    0x2a => 0x0e
    _ => return None
  }
  system_acpi_state_description(offset)
}

///|
pub fn ReportedAcpiPowerState::device_label(self : ReportedAcpiPowerState) -> String? {
  match self.device_raw {
    0 => Some("ACPI D0")
    1 => Some("ACPI D1")
    2 => Some("ACPI D2")
    3 => Some("ACPI D3")
    0x2a => Some("Device ACPI state reported as unknown")
    _ => None
  }
}

///|
pub fn Response::reported_acpi_power_state(
  self : Response,
) -> ReportedAcpiPowerState raise ProtocolError {
  let data = command_data(self, "Get ACPI Power State")
  guard data.length() == 2 else {
    raise invalid("Get ACPI Power State payload must contain 2 bytes")
  }
  { system_raw: data[0], device_raw: data[1] }
}

///|
/// Read the two settings already stored in the addressed controller.
/// Does not run a chassis command or write power state.
pub async fn Client::reported_acpi_power_state(self : Client) -> ReportedAcpiPowerState {
  self.exchange(6, 7, b"").reported_acpi_power_state()
}
