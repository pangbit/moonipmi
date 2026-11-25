///|
#derive(Eq, @debug.Debug)
pub(all) enum FruCompatibilityKind {
  BaseCompatibility
  ExtendedCompatibility
}

///|
pub extend FruCompatibilityKind with Eq::{equal, not_equal}

///|
pub extend FruCompatibilityKind with @debug.Debug::{to_repr}

///|
/// A vendor-defined compatibility declaration; not a verdict about a part.
#derive(Eq, @debug.Debug)
pub struct FruCompatibilityDeclaration {
  kind : FruCompatibilityKind
  defining_vendor_raw : Bytes
  entity_id : Byte
  base_code : Byte
  start_code_raw : Byte
  range_mask_raw : Bytes
}

///|
pub extend FruCompatibilityDeclaration with Eq::{equal, not_equal}

///|
pub extend FruCompatibilityDeclaration with @debug.Debug::{to_repr}

///|
/// Return the known standard field encoding only. Do not clear the high
/// reserved bit or treat the reserved values 00h/7Fh as valid start codes.
pub fn FruCompatibilityDeclaration::start_code(self : FruCompatibilityDeclaration) -> Byte? {
  if self.start_code_raw > 0 && self.start_code_raw < 0x7f {
    Some(self.start_code_raw)
  } else {
    None
  }
}

///|
/// Preserve Base and Extended records in their original order (FRU §18.5–6).
/// Mask bytes and vendor-defined meanings are intentionally not expanded,
/// matched, verified or used to choose equipment.
pub fn FruInventory::compatibility_declarations(
  self : FruInventory,
) -> Array[FruCompatibilityDeclaration] raise ProtocolError {
  let declarations : Array[FruCompatibilityDeclaration] = []
  guard self.multirecord is Some(data) else { return declarations }
  fru_multirecord(data, 0, data.length(), fn(kind, start, end) raise ProtocolError {
    if kind == 4 || kind == 5 {
      guard end - start >= 7 else {
        raise invalid("FRU compatibility record must contain at least 7 bytes")
      }
      declarations.push({
        kind: if kind == 4 { BaseCompatibility } else { ExtendedCompatibility },
        defining_vendor_raw: slice(data, start, start + 3),
        entity_id: data[start + 3],
        base_code: data[start + 4],
        start_code_raw: data[start + 5],
        range_mask_raw: slice(data, start + 6, end),
      })
    }
  })
  declarations
}
