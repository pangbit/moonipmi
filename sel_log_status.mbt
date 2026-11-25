///|
fn log_status_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1, Event Logging Disabled sensor type 0x10.
  match offset {
    0 => Some("Correctable memory-error logging disabled")
    1 => Some("Selected event type logging disabled")
    2 => Some("Event log reset or cleared")
    3 => Some("All event logging disabled")
    4 => Some("Event log full")
    5 => Some("Event log almost full")
    6 => Some("Correctable machine-check logging disabled")
    _ => None
  }
}

///|
/// The historical percentage in a standard, explicitly tagged SEL Almost
/// Full event. Missing, out-of-range and OEM values are not estimates.
pub fn SelEvent::logged_sel_fill_percent(self : SelEvent) -> Byte? {
  guard self.revision == 4 &&
    self.sensor_type == 0x10 &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 else {
    return None
  }
  let first = self.event_data[0]
  let percent = self.event_data[2]
  guard (first & 0x3f) == 0x35 && percent <= 100 else { return None }
  Some(percent)
}
