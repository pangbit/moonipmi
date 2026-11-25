///|
/// These IPMI Table 42-3 entries report categories, not instructions or
/// a correlation with current power, installed parts, or sensor readings.
fn platform_state_description(sensor : Int32, offset : Int32) -> String? {
  match sensor {
    0x13 => [
      "Front-panel diagnostic NMI", "Bus access timed out", "I/O channel check NMI",
      "Software-generated NMI", "PCI parity error (PERR)", "PCI system error (SERR)",
      "EISA fail-safe timed out", "Correctable bus error", "Uncorrectable bus error",
      "Fatal NMI", "Fatal bus error", "Bus running in a degraded state",
    ].get(offset)
    0x14 => [
      "Power button pressed", "Sleep button pressed", "Reset button pressed",
      "FRU latch open", "FRU service requested",
    ].get(offset)
    0x1b => ["Cable or interconnect connected", "Cable or interconnect configuration error"].get(offset)
    0x24 => [
      "Platform generated a page", "Platform generated a LAN alert",
      "Platform Event Trap generated (PET)", "Platform generated an OEM SNMP trap",
    ].get(offset)
    0x27 => ["LAN heartbeat loss reported", "LAN heartbeat reported"].get(offset)
    0x29 => ["Low battery (predictive failure)", "Battery failure", "Battery presence detected"].get(offset)
    _ => None
  }
}

///|
fn recorded_platform_security_description(offset : Int32) -> String? {
  // Only an already recorded category; no credential or policy is decoded.
  [
    "Front-panel lockout violation attempt reported",
    "Pre-boot user password violation reported",
    "Pre-boot setup password violation reported",
    "Network-boot password violation reported",
    "Other pre-boot password violation reported",
    "Out-of-band access password violation reported",
  ].get(offset)
}
