///|
/// Meaning of an explicitly stored SMBIOS System Unique ID copy. These
/// statuses do not establish an FRU's identity or present system state.
#derive(Eq, @debug.Debug)
pub(all) enum FruSystemGuidStatus {
  FruGuidDeclared
  FruGuidNotPresent
  FruGuidUnset
}

///|
pub extend FruSystemGuidStatus with Eq::{equal, not_equal}

///|
pub extend FruSystemGuidStatus with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct FruSystemGuid {
  raw : Bytes
}

///|
pub extend FruSystemGuid with Eq::{equal, not_equal}

///|
pub extend FruSystemGuid with @debug.Debug::{to_repr}

///|
pub fn FruSystemGuid::status(self : FruSystemGuid) -> FruSystemGuidStatus {
  if self.raw == Bytes::make(16, 0) {
    FruGuidNotPresent
  } else if self.raw == Bytes::make(16, 0xff) {
    FruGuidUnset
  } else {
    FruGuidDeclared
  }
}

///|
/// FRU §18.4 System Unique ID (Management Access 03h, subrecord 07h).
/// Preserve declaration order, duplicates and byte order. Do not interpret
/// any URL/address types, substitute serials, or resolve a device.
pub fn FruInventory::recorded_system_guids(self : FruInventory) -> Array[FruSystemGuid] raise ProtocolError {
  let result : Array[FruSystemGuid] = []
  guard self.multirecord is Some(data) else { return result }
  fru_multirecord(data, 0, data.length(), fn(kind, start, end) raise ProtocolError {
    if kind == 3 {
      guard end > start else { raise invalid("missing FRU Management Access subrecord type") }
      if data[start] == 7 {
        guard end - start == 17 else {
          raise invalid("FRU System Unique ID must contain exactly 16 bytes")
        }
        result.push({ raw: slice(data, start + 1, end) })
      }
    }
  })
  result
}
