///|
/// Recorded module code associated with a standard Memory Spare event
/// (Table 42-3). Only the explicitly tagged Event Data 3 is interpreted.
/// The code is relative to the sensor entity, not a verified DIMM, slot,
/// serial or asset identity. Other memory event offsets remain raw.
pub fn SelEvent::reported_memory_spare_module(self : SelEvent) -> Byte? {
  if self.revision == 4 &&
    self.sensor_type == 0x0c &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 &&
    (self.event_data[0] & 0x3f) == 0x38 {
    Some(self.event_data[2])
  } else {
    None
  }
}
