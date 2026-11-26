///|
/// Stored sharing fields of a Compact Sensor SDR (IPMI Table 43-2).
#derive(Eq, @debug.Debug)
pub struct SdrCompactSharing {
  share_count : Int32
  modifier_type_raw : Byte
  modifier_offset : Int32
  entity_instance_increments : Bool
}

///|
pub extend SdrCompactSharing with Eq::{equal, not_equal}

///|
pub extend SdrCompactSharing with @debug.Debug::{to_repr}

///|
/// Table 43-2 names only codes 0 and 1. Other codes remain available verbatim.
pub fn SdrCompactSharing::modifier_label(self : SdrCompactSharing) -> String? {
  match self.modifier_type_raw {
    0 => Some("numeric")
    1 => Some("alpha")
    _ => None
  }
}

///|
/// A Compact record with a zero share count still has both sharing bytes.
pub fn SdrRecord::stored_compact_sharing(self : SdrRecord) -> SdrCompactSharing? raise ProtocolError {
  guard self.record_type == 2 && self.saved_reading_sensor() is Some(sensor) else {
    return None
  }
  let modifier = self.data[19]
  Some({
    share_count: sensor.sharing_count,
    modifier_type_raw: (self.data[18] >> 4) & 3,
    modifier_offset: (modifier & 0x7f).to_int(),
    entity_instance_increments: (modifier & 0x80) != 0,
  })
}
