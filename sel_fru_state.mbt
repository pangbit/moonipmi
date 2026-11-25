///|
fn fru_state_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 FRU State, sensor type 0x2c.
  let labels = [
    "FRU not installed", "FRU inactive (standby or hot spare)",
    "FRU activation requested", "FRU activation in progress", "FRU active",
    "FRU deactivation requested", "FRU deactivation in progress",
    "FRU communication lost",
  ]
  labels.get(offset)
}

///|
/// A recorded FRU State extension, not a physical slot or asset association.
/// All codes remain available even if a label cannot be safely derived.
#derive(Eq, @debug.Debug)
pub struct SelFruStateContext {
  state_code : Byte
  previous_state_code : Byte
  cause_code : Byte
}

///|
pub extend SelFruStateContext with Eq::{equal, not_equal}

///|
pub extend SelFruStateContext with @debug.Debug::{to_repr}

///|
pub fn SelFruStateContext::cause_label(self : SelFruStateContext) -> String? {
  match self.cause_code {
    0 => Some("normal state change")
    1 => Some("state change requested by external software")
    2 => Some("handle latch changed")
    3 => Some("hot-swap button pressed")
    4 => Some("state change initiated by FRU")
    5 => Some("communication lost")
    6 => Some("communication lost due to local failure")
    7 => Some("unexpected extraction")
    8 => Some("operator intervention or update")
    9 => Some("IPMB address could not be computed")
    10 => Some("unexpected deactivation")
    15 => Some("reported cause unknown")
    _ => None
  }
}

///|
/// The current offset can be used when the previous state is unknown. A
/// repeated offset is not confirmation of a separately known previous state.
pub fn SelFruStateContext::previous_state_label(self : SelFruStateContext) -> String? {
  if self.previous_state_code == self.state_code {
    None
  } else {
    fru_state_description(self.previous_state_code.to_int())
  }
}

///|
pub fn SelEvent::fru_state_context(self : SelEvent) -> SelFruStateContext? {
  guard self.revision == 4 &&
    self.sensor_type == 0x2c &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 else {
    return None
  }
  let first = self.event_data[0]
  let state_code = first & 0x0f
  guard (first & 0xc0) == 0xc0 && state_code < 8 else { return None }
  let second = self.event_data[1]
  Some({ state_code, previous_state_code: second & 0x0f, cause_code: second >> 4 })
}
