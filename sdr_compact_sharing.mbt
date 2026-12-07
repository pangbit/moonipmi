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
  guard self.record_type == 2 && self.saved_reading_sensor() is Some(_) else {
    return None
  }
  Some(self.compact_sharing_fields())
}

///|
fn SdrRecord::compact_sharing_fields(self : SdrRecord) -> SdrCompactSharing {
  let sharing = self.data[18]
  let modifier = self.data[19]
  {
    share_count: (sharing & 15).to_int(),
    modifier_type_raw: (sharing >> 4) & 3,
    modifier_offset: (modifier & 0x7f).to_int(),
    entity_instance_increments: (modifier & 0x80) != 0,
  }
}

///|
fn compact_alpha_suffix(index : Int32) -> String {
  let last = (65 + index % 26).unsafe_to_char()
  if index < 26 {
    last.to_string()
  } else {
    // The seven-bit offset plus a four-bit share count fits two letters.
    String::from_array([(64 + index / 26).unsafe_to_char(), last])
  }
}

///|
/// Resolve Full or Compact sensor identities from this record. A shared Compact
/// record uses the Table 43-2 name suffix, consecutive sensor numbers, and fixed
/// or consecutive entity instances. Each resolved view represents one sensor
/// and keeps the original name bytes, owner, channel, and LUN. Call
/// stored_compact_sharing() on the original record for its sharing fields.
pub fn SdrRecord::sensor_instances(self : SdrRecord) -> Array[SdrSensor] raise ProtocolError {
  guard self.sensor() is Some(sensor) else { return [] }
  guard sensor.record_type == 2 else { return [sensor] }
  let sharing = self.compact_sharing_fields()
  let count = sharing.share_count.max(1)
  let start = sensor.number.to_int()
  guard start + count - 1 < 0xff else {
    raise invalid("Compact Sensor sharing reaches the reserved sensor number")
  }
  guard count > 1 else { return [sensor] }
  let entity_step = if sharing.entity_instance_increments { 1 } else { 0 }
  guard sensor.entity_instance + entity_step * (count - 1) <= 0x7f else {
    raise invalid("Compact Sensor sharing exceeds the entity instance range")
  }
  guard sharing.modifier_type_raw <= 1 else {
    raise invalid("reserved Compact Sensor ID modifier")
  }
  guard sensor.name is Some(name) else {
    raise invalid("unsupported shared Compact Sensor ID encoding")
  }
  let instances = []
  for index in 0..<count {
    let offset = sharing.modifier_offset + index
    let suffix = if sharing.modifier_type_raw == 0 {
      offset.to_string()
    } else {
      compact_alpha_suffix(offset)
    }
    instances.push({
      ..sensor,
      name: Some(name + suffix),
      number: (start + index).to_byte(),
      entity_instance: sensor.entity_instance + entity_step * index,
      sharing_count: 1,
    })
  }
  instances
}
