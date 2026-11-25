///|
fn mc_acpi_state_text(state : @ipmi.ReportedAcpiPowerState) -> String {
  let system = state.system_label().unwrap_or("unrecognized")
  let device = state.device_label().unwrap_or("unrecognized")
  "ACPI settings reported by the controller, not a power measurement\n" +
  "  System : \{system} (0x\{state.system_raw.to_hex()})\n" +
  "  Device : \{device} (0x\{state.device_raw.to_hex()})\n"
}
