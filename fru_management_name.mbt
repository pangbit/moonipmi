///|
#derive(Eq, @debug.Debug)
pub(all) enum FruManagementNameKind {
  StoredSystemName
  StoredComponentName
}

///|
pub extend FruManagementNameKind with Eq::{equal, not_equal}

///|
pub extend FruManagementNameKind with @debug.Debug::{to_repr}

///|
/// Stored display text and original bytes, never a routing or identity key.
#derive(Eq, @debug.Debug)
pub struct FruManagementName {
  kind : FruManagementNameKind
  raw : Bytes
  text : String?
}

///|
pub extend FruManagementName with Eq::{equal, not_equal}

///|
pub extend FruManagementName with @debug.Debug::{to_repr}

///|
/// FRU §18.4 Management Access subrecords 02h and 05h only. Preserve
/// duplicates, order and undisplayable bytes; ignore URL and address fields.
pub fn FruInventory::recorded_management_names(
  self : FruInventory,
) -> Array[FruManagementName] raise ProtocolError {
  let result : Array[FruManagementName] = []
  guard self.multirecord is Some(data) else { return result }
  fru_multirecord(data, 0, data.length(), fn(record_kind, start, end) raise ProtocolError {
    guard record_kind == 3 else { return }
    guard start < end else { raise invalid("missing FRU Management Access subrecord type") }
    let (kind, maximum) = match data[start] {
      2 => (StoredSystemName, 64)
      5 => (StoredComponentName, 256)
      _ => return
    }
    let raw = slice(data, start + 1, end)
    let text = if raw.length() >= 8 && raw.length() <= maximum {
      stored_latin1_text(raw)
    } else {
      None
    }
    result.push({ kind, raw, text })
  })
  result
}
