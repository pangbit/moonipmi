///|
/// An offline view of one ACPI SPMI revision-5 table (IPMI Table C3-1).
/// Boot-time declarations are not current resources or usable routes.
#derive(Eq, @debug.Debug)
pub struct HostSpmiDescription {
  interface_raw : Byte
  specification_revision_raw : Bytes
  interrupt_flags_raw : Byte
  gpe_raw : Byte
  global_interrupt_raw : UInt32
  pci_flags_raw : Byte
  gas_raw : Bytes
  locator_raw : Bytes
  raw : Bytes
}

///|
pub extend HostSpmiDescription with Eq::{equal, not_equal}

///|
pub extend HostSpmiDescription with @debug.Debug::{to_repr}

///|
pub fn HostSpmiDescription::interface_kind(self : HostSpmiDescription) -> HostInterfaceKind? {
  match self.interface_raw {
    1 => Some(Kcs)
    2 => Some(Smic)
    3 => Some(Bt)
    4 => Some(Ssif)
    _ => None
  }
}

///|
pub fn HostSpmiDescription::gpe(self : HostSpmiDescription) -> Byte? {
  match self.interface_kind() {
    Some(Kcs | Smic | Bt) if (self.interrupt_flags_raw & 1) != 0 =>
      Some(self.gpe_raw)
    _ => None
  }
}

///|
pub fn HostSpmiDescription::global_interrupt(self : HostSpmiDescription) -> UInt32? {
  if (self.interrupt_flags_raw & 2) != 0 {
    Some(self.global_interrupt_raw)
  } else {
    None
  }
}

///|
/// A declared namespace for the four raw locator bytes. No address is resolved.
pub fn HostSpmiDescription::pci_locator_declared(self : HostSpmiDescription) -> Bool? {
  let pci = (self.pci_flags_raw & 1) != 0
  match self.interface_kind() {
    Some(Ssif) if pci => None
    Some(_) => Some(pci)
    None => None
  }
}

///|
/// Check framing and checksum for the supported layout, preserving reserved
/// and inconsistent declarations verbatim. Does not open any host interface.
pub fn decode_host_spmi(raw : Bytes) -> HostSpmiDescription raise ProtocolError {
  guard raw.length() == 65 else { raise invalid("SPMI table must contain 65 bytes") }
  guard slice(raw, 0, 4) == b"SPMI" else { raise invalid("expected ACPI SPMI signature") }
  guard u32(raw, 4) == 65U else { raise invalid("incorrect SPMI declared length") }
  guard raw[8] == 5 else { raise invalid("expected ACPI SPMI revision 5") }
  let mut checksum = 0
  for byte_ in raw {
    checksum = (checksum + byte_.to_int()) & 255
  }
  guard checksum == 0 else { raise invalid("invalid SPMI table checksum") }
  {
    interface_raw: raw[36],
    specification_revision_raw: slice(raw, 38, 40),
    interrupt_flags_raw: raw[40],
    gpe_raw: raw[41],
    global_interrupt_raw: u32(raw, 44),
    pci_flags_raw: raw[43],
    gas_raw: slice(raw, 48, 60),
    locator_raw: slice(raw, 60, 64),
    raw,
  }
}
