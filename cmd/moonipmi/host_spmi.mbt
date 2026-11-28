///|
fn host_spmi_hex(raw : Bytes) -> String {
  [ for byte_ in raw => byte_.to_hex() ].join("")
}

///|
async fn run_host_spmi_decode(path : String) -> Unit {
  let table = @ipmi.decode_host_spmi(read_local_capture(path, 65L, "SPMI table"))
  let kind = match table.interface_kind() {
    Some(Kcs) => "KCS"
    Some(Smic) => "SMIC"
    Some(Bt) => "BT"
    Some(Ssif) => "SSIF"
    None => "unrecognized"
  }
  let spec = host_spmi_hex(table.specification_revision_raw)
  let gpe = table.gpe().map(value => "0x\{value.to_hex()}").unwrap_or("not applicable or not declared")
  let int_value = table.global_interrupt().map(value => value.to_string()).unwrap_or("not declared")
  let int_raw = table.global_interrupt_raw.to_string(radix=16).pad_start(8, '0')
  let space = match (table.interface_kind(), table.gas_raw[0]) {
    (Some(Ssif), 4) => "SMBus"
    (Some(Kcs | Smic | Bt), 0) => "system memory"
    (Some(Kcs | Smic | Bt), 1) => "system I/O"
    _ => "unrecognized or inconsistent"
  }
  let locator = match table.pci_locator_declared() {
    Some(true) => "PCI locator bytes"
    Some(false) => "ACPI _UID bytes"
    None => "Locator bytes (uninterpreted)"
  }
  let compatibility = [table.raw[37], table.raw[42], table.raw[64]].map(value => value.to_hex()).join("/")
  let lines = [
    "Saved ACPI SPMI revision 5 (boot-time declarations, not current resources)",
    "  Interface          : \{kind} (raw 0x\{table.interface_raw.to_hex()})",
    "  IPMI Revision Raw  : \{spec}",
    "  Interrupt Flags    : 0x\{table.interrupt_flags_raw.to_hex()}",
    "  SCI GPE            : \{gpe} (raw 0x\{table.gpe_raw.to_hex()})",
    "  Global Interrupt   : \{int_value} (raw 0x\{int_raw})",
    "  GAS Space          : \{space} (raw 0x\{table.gas_raw[0].to_hex()})",
    "  GAS Raw            : \{host_spmi_hex(table.gas_raw)}",
    "  PCI Flags (raw)    : 0x\{table.pci_flags_raw.to_hex()}",
    "  \{locator}: \{host_spmi_hex(table.locator_raw)}",
    "  Compatibility bytes (raw): \{compatibility}",
  ]
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
