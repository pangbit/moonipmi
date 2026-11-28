///|
fn host_smbios_optional_raw(value : Byte?) -> String {
  value.map(raw => "0x\{raw.to_hex()}").unwrap_or("not in formatted area")
}

///|
async fn run_host_smbios_ipmi_decode(path : String) -> Unit {
  let record = @ipmi.decode_host_smbios_ipmi(
    read_local_capture(path, 257L, "SMBIOS IPMI record"),
  )
  let kind = match record.interface_kind() {
    Some(Kcs) => "KCS"
    Some(Smic) => "SMIC"
    Some(Bt) => "BT"
    Some(Ssif) => "SSIF"
    None => if record.interface_raw == 0 { "unknown" } else { "unrecognized" }
  }
  let revision = match record.specification_revision() {
    Some((major, minor)) => "\{major}.\{minor}"
    None => "unrecognized"
  }
  let space = match record.io_space_declared() {
    Some(true) => "I/O"
    Some(false) => "memory mapped"
    None => "not interpreted"
  }
  let spacing = record
    .register_spacing_bytes()
    .map(value => "\{value} byte(s)")
    .unwrap_or("not interpreted")
  let irq = match record.interrupt_flags() {
    Some(flags) => {
      let level = if flags.level_triggered { "level" } else { "edge" }
      let polarity = if flags.active_high {
        "active high"
      } else {
        "active low"
      }
      "\{level}, \{polarity}"
    }
    None => "not specified or not interpreted"
  }
  let interrupt = record
    .interrupt_number()
    .map(value => value.to_int().to_string())
    .unwrap_or("not specified or not interpreted")
  let base = [ for byte_ in record.base_address_raw => byte_.to_hex() ].join("")
  let storage = if record.nv_storage_raw == 0xff {
    "none indicated"
  } else {
    "declared"
  }
  let lines = [
    "Saved SMBIOS type 38 (reported, not current resources)",
    "  Handle             : 0x\{sensor_hex(record.handle, 4)}",
    "  Interface          : \{kind} (raw 0x\{record.interface_raw.to_hex()})",
    "  IPMI Revision      : \{revision} (raw 0x\{record.specification_raw.to_hex()})",
    "  I2C Target (raw)   : 0x\{record.i2c_target_raw.to_hex()}",
    "  NV Storage         : \{storage} (raw 0x\{record.nv_storage_raw.to_hex()})",
    "  Base Address Space : \{space}",
    "  Base Address (raw) : \{base}",
    "  Modifier (raw)     : \{host_smbios_optional_raw(record.modifier_raw)}",
    "  Register Spacing   : \{spacing}",
    "  Interrupt Flags    : \{irq}",
    "  Interrupt Number   : \{interrupt} (raw \{host_smbios_optional_raw(record.interrupt_raw)})",
  ]
  if !record.extension_raw.is_empty() {
    let raw = [ for byte_ in record.extension_raw => byte_.to_hex() ].join("")
    lines.push("  Extension (raw)    : \{raw}")
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
