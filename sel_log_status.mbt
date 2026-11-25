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

///|
/// Reported scope of a historical correctable machine-check logging event.
/// A number is not a physical CPU or a match to a currently installed part.
#derive(Eq, @debug.Debug)
pub(all) enum SelMachineCheckLoggingScope {
  AllProcessorSensors
  ProcessorEntityInstance(Byte)
  VendorProcessorNumber(Byte)
  UnclassifiedProcessor(number~ : Byte, qualifier_raw~ : Byte)
}

///|
pub extend SelMachineCheckLoggingScope with Eq::{equal, not_equal}

///|
pub extend SelMachineCheckLoggingScope with @debug.Debug::{to_repr}

///|
/// IPMI Table 42-3, Event Logging Disabled offset 06h. Only explicitly
/// absent fields permit the defaults. Unrecognized qualifier bits are not
/// masked into a known processor namespace.
pub fn SelEvent::machine_check_logging_scope(self : SelEvent) -> SelMachineCheckLoggingScope? {
  guard self.revision == 4 && self.sensor_type == 0x10 &&
    self.event_type == 0x6f && self.event_data.length() == 3 else {
    return None
  }
  let first = self.event_data[0]
  guard (first & 15) == 6 else { return None }
  let processor_tag = first & 0xc0
  let qualifier_tag = first & 0x30
  if processor_tag == 0 && qualifier_tag == 0 {
    return Some(AllProcessorSensors)
  }
  guard processor_tag == 0xc0 else { return None }
  let number = self.event_data[1]
  let qualifier = self.event_data[2]
  if qualifier_tag == 0 || (qualifier_tag == 0x30 && qualifier == 0) {
    Some(ProcessorEntityInstance(number))
  } else if qualifier_tag == 0x30 && qualifier == 0x80 {
    Some(VendorProcessorNumber(number))
  } else {
    Some(UnclassifiedProcessor(number~, qualifier_raw=qualifier))
  }
}
