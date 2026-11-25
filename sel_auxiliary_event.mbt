///|
/// A reported auxiliary event, not a current log state or a cross-log link.
#derive(Eq, @debug.Debug)
pub struct SelAuxiliaryLogEvent {
  action_code : Byte
  log_code : Byte
}

///|
pub extend SelAuxiliaryLogEvent with Eq::{equal, not_equal}

///|
pub extend SelAuxiliaryLogEvent with @debug.Debug::{to_repr}

///|
pub fn SelAuxiliaryLogEvent::action_label(self : SelAuxiliaryLogEvent) -> String? {
  match self.action_code {
    0 => Some("entry added")
    1 => Some("entry added without a standard IPMI mapping")
    2 => Some("entry added alongside SEL entries (reported)")
    3 => Some("log cleared")
    4 => Some("log disabled")
    5 => Some("log enabled")
    _ => None
  }
}

///|
pub fn SelAuxiliaryLogEvent::log_kind(self : SelAuxiliaryLogEvent) -> SelAuxiliaryLog? {
  match self.log_code {
    0 => Some(MachineCheckLog)
    1 => Some(OemLogOne)
    2 => Some(OemLogTwo)
    _ => None
  }
}

///|
/// IPMI Table 42-3: System Event offset 03h has an optional standard
/// Event Data 2 extension. Neither log is read or matched to the event.
pub fn SelEvent::auxiliary_log_event(self : SelEvent) -> SelAuxiliaryLogEvent? {
  if self.revision == 4 && self.sensor_type == 0x12 &&
    self.event_type == 0x6f && self.event_data.length() == 3 &&
    (self.event_data[0] & 0xcf) == 0xc3 {
    let byte_ = self.event_data[1]
    Some({ action_code: byte_ >> 4, log_code: byte_ & 15 })
  } else {
    None
  }
}
