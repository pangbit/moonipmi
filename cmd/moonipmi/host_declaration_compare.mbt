///|
async fn run_host_declaration_compare(spmi : String, smbios : String) -> Unit {
  let facts = @ipmi.compare_saved_host_declarations(
    read_local_capture(spmi, 65L, "SPMI table"),
    read_local_capture(smbios, 257L, "SMBIOS IPMI record"),
  )
  let kind = fn(value : @ipmi.HostInterfaceKind?) {
    match value {
      Some(Kcs) => "KCS"
      Some(Smic) => "SMIC"
      Some(Bt) => "BT"
      Some(Ssif) => "SSIF"
      None => "not interpreted"
    }
  }
  let revision = fn(value : (Int32, Int32)?) {
    match value {
      Some((major, minor)) => "\{major}.\{minor}"
      None => "not comparable in common format"
    }
  }
  let relation = fn(value : @ipmi.HostDeclarationRelation) {
    match value {
      SameDeclaredField => "same"
      DistinctDeclaredFields => "different"
      UnknownOrIncomparable => "not comparable"
    }
  }
  let spec = host_spmi_hex(facts.spmi_revision_raw)
  let lines = [
    "Saved host declarations (not identity, a route or current resources)",
    "  SPMI interface    : \{kind(facts.spmi_interface)} (raw 0x\{facts.spmi_interface_raw.to_hex()})",
    "  Type 38 interface : \{kind(facts.smbios_interface)} (raw 0x\{facts.smbios_interface_raw.to_hex()})",
    "  Interface fields  : \{relation(facts.interface_relation)}",
    "  SPMI revision     : \{revision(facts.spmi_revision)} (raw \{spec})",
    "  Type 38 revision  : \{revision(facts.smbios_revision)} (raw \{facts.smbios_revision_raw.to_hex()})",
    "  Revision fields   : \{relation(facts.revision_relation)}",
  ]
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
