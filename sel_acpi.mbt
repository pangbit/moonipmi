///|
fn system_acpi_state_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 System ACPI Power State, sensor type 0x22. This is
  // not the generic discrete ACPI device D-state category.
  match offset {
    0x00 => Some("System ACPI S0/G0 working")
    0x01 => Some("System ACPI S1 sleep; hardware and CPU context retained")
    0x02 => Some("System ACPI S2 sleep; CPU context lost")
    0x03 => Some("System ACPI S3 sleep; memory retained")
    0x04 => Some("System ACPI S4 non-volatile sleep")
    0x05 => Some("System ACPI S5/G2 soft-off")
    0x06 => Some("System ACPI S4/S5 soft-off; exact state unspecified")
    0x07 => Some("System ACPI G3 mechanical off")
    0x08 => Some("System ACPI S1/S2/S3 sleep; exact state unspecified")
    0x09 => Some("System ACPI G1 sleep; exact S1-S4 state unspecified")
    0x0a => Some("System ACPI S5 entered by override")
    0x0b => Some("System ACPI legacy on")
    0x0c => Some("System ACPI legacy off")
    0x0e => Some("System ACPI state reported as unknown")
    _ => None
  }
}
