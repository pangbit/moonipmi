///|
/// Reported trigger and polarity in a saved Type 38 formatted area.
#derive(Eq, @debug.Debug)
pub struct HostSmbiosIrqFlags {
  active_high : Bool
  level_triggered : Bool
}

///|
pub extend HostSmbiosIrqFlags with Eq::{equal, not_equal}

///|
pub extend HostSmbiosIrqFlags with @debug.Debug::{to_repr}

///|
/// A saved SMBIOS IPMI Device Information record. No address in this
/// evidence is resolved, accessed or assumed to be current.
#derive(Eq, @debug.Debug)
pub struct HostSmbiosIpmiDescription {
  handle : Int32
  interface_raw : Byte
  specification_raw : Byte
  i2c_target_raw : Byte
  nv_storage_raw : Byte
  base_address_raw : Bytes
  modifier_raw : Byte?
  interrupt_raw : Byte?
  extension_raw : Bytes
  string_terminator_present : Bool
  raw : Bytes
}

///|
pub extend HostSmbiosIpmiDescription with Eq::{equal, not_equal}

///|
pub extend HostSmbiosIpmiDescription with @debug.Debug::{to_repr}

///|
pub fn HostSmbiosIpmiDescription::interface_kind(self : HostSmbiosIpmiDescription) -> HostInterfaceKind? {
  match self.interface_raw {
    1 => Some(Kcs)
    2 => Some(Smic)
    3 => Some(Bt)
    4 => Some(Ssif)
    _ => None
  }
}

///|
pub fn HostSmbiosIpmiDescription::specification_revision(self : HostSmbiosIpmiDescription) -> (Int32, Int32)? {
  let major = (self.specification_raw >> 4).to_int()
  let minor = (self.specification_raw & 15).to_int()
  if major <= 9 && minor <= 9 { Some((major, minor)) } else { None }
}

///|
pub fn HostSmbiosIpmiDescription::io_space_declared(self : HostSmbiosIpmiDescription) -> Bool? {
  match self.interface_kind() {
    Some(Kcs | Smic | Bt) => Some((self.base_address_raw[0] & 1) != 0)
    _ => None
  }
}

///|
pub fn HostSmbiosIpmiDescription::register_spacing_bytes(self : HostSmbiosIpmiDescription) -> Int32? {
  guard self.io_space_declared() is Some(_) && self.modifier_raw is Some(value) else {
    return None
  }
  match value >> 6 {
    0 => Some(1)
    1 => Some(4)
    2 => Some(2)
    _ => None
  }
}

///|
pub fn HostSmbiosIpmiDescription::interrupt_flags(self : HostSmbiosIpmiDescription) -> HostSmbiosIrqFlags? {
  guard self.io_space_declared() is Some(_) && self.modifier_raw is Some(value) &&
    (value & 8) != 0 else {
    return None
  }
  Some({ active_high: (value & 2) != 0, level_triggered: (value & 1) != 0 })
}

///|
pub fn HostSmbiosIpmiDescription::interrupt_number(self : HostSmbiosIpmiDescription) -> Byte? {
  guard self.interrupt_flags() is Some(_) && self.interrupt_raw is Some(number) &&
    number != 0 else {
    return None
  }
  Some(number)
}

///|
/// Decode a single saved Type 38 per DSP0134 §7.39. Accept the formatted
/// area or that same area followed by the empty double-NUL string section.
/// Longer formatted areas keep their extensions opaque.
pub fn decode_host_smbios_ipmi(raw : Bytes) -> HostSmbiosIpmiDescription raise ProtocolError {
  guard raw.length() >= 16 && raw.length() <= 257 else {
    raise invalid("SMBIOS IPMI record must contain 16..257 bytes")
  }
  guard raw[0] == 38 else { raise invalid("expected SMBIOS IPMI Device Information type 38") }
  let size = raw[1].to_int()
  guard size >= 16 && size <= raw.length() else { raise invalid("invalid SMBIOS IPMI formatted length") }
  let terminator = raw.length() == size + 2 && raw[size] == 0 && raw[size + 1] == 0
  guard raw.length() == size || terminator else { raise invalid("unexpected data after the SMBIOS IPMI formatted area") }
  {
    handle: u16(raw, 2),
    interface_raw: raw[4],
    specification_raw: raw[5],
    i2c_target_raw: raw[6],
    nv_storage_raw: raw[7],
    base_address_raw: slice(raw, 8, 16),
    modifier_raw: if size >= 17 { Some(raw[16]) } else { None },
    interrupt_raw: if size >= 18 { Some(raw[17]) } else { None },
    extension_raw: if size > 18 { slice(raw, 18, size) } else { b"" },
    string_terminator_present: terminator,
    raw,
  }
}
