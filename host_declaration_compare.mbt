///|
/// A comparison of one common declared field, not of device identity or
/// validity. Even differing fields can describe separate valid interfaces.
#derive(Eq, @debug.Debug)
pub(all) enum HostDeclarationRelation {
  SameDeclaredField
  DistinctDeclaredFields
  UnknownOrIncomparable
}

///|
pub extend HostDeclarationRelation with Eq::{equal, not_equal}

///|
pub extend HostDeclarationRelation with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct HostDeclarationComparison {
  spmi_interface_raw : Byte
  smbios_interface_raw : Byte
  spmi_interface : HostInterfaceKind?
  smbios_interface : HostInterfaceKind?
  spmi_revision_raw : Bytes
  smbios_revision_raw : Byte
  spmi_revision : (Int32, Int32)?
  smbios_revision : (Int32, Int32)?
  interface_relation : HostDeclarationRelation
  revision_relation : HostDeclarationRelation
}

///|
pub extend HostDeclarationComparison with Eq::{equal, not_equal}

///|
pub extend HostDeclarationComparison with @debug.Debug::{to_repr}

///|
fn[T : Eq] compare_common_declaration(before : T?, after : T?) -> HostDeclarationRelation {
  match (before, after) {
    (Some(left), Some(right)) if left == right => SameDeclaredField
    (Some(_), Some(_)) => DistinctDeclaredFields
    _ => UnknownOrIncomparable
  }
}

///|
/// Only compare versions the two formats can represent at the same
/// precision. IPMI Table C3-1: e.g. bytes 01 50 represent 1.5.
fn spmi_common_revision(raw : Bytes) -> (Int32, Int32)? {
  let major = raw[0].to_int()
  let minor = (raw[1] >> 4).to_int()
  if major >= 1 && major <= 9 && minor <= 9 && (raw[1] & 15) == 0 {
    Some((major, minor))
  } else {
    None
  }
}

///|
/// Compare only common declarations in two explicitly supplied firmware
/// files. PCI addresses, I/O ranges and interrupts are not compared,
/// resolved or used, even when both interface labels agree.
pub fn compare_saved_host_declarations(
  acpi : Bytes,
  smbios : Bytes,
) -> HostDeclarationComparison raise ProtocolError {
  let table = decode_host_spmi(acpi)
  let device = decode_host_smbios_ipmi(smbios)
  let spmi_interface = table.interface_kind()
  let smbios_interface = device.interface_kind()
  let spmi_revision = spmi_common_revision(table.specification_revision_raw)
  let smbios_revision = match device.specification_revision() {
    Some((major, minor)) if major > 0 => Some((major, minor))
    _ => None
  }
  {
    spmi_interface_raw: table.interface_raw,
    smbios_interface_raw: device.interface_raw,
    spmi_interface,
    smbios_interface,
    spmi_revision_raw: table.specification_revision_raw,
    smbios_revision_raw: device.specification_raw,
    spmi_revision,
    smbios_revision,
    interface_relation: compare_common_declaration(spmi_interface, smbios_interface),
    revision_relation: compare_common_declaration(spmi_revision, smbios_revision),
  }
}
