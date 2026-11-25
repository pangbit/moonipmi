///|
fn system_event_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 System Event, sensor type 0x12.
  let labels = [
    "System reconfiguration reported",
    "OEM system boot event",
    "Undetermined system hardware failure",
    "Auxiliary log entry action reported",
    "Platform event filtering prepared an action; outcome unknown",
    "Timestamp clock synchronization marker",
  ]
  labels.get(offset)
}

///|
/// A reported clock kind. The SEL clock marker also covers a shared SEL/SDR
/// clock, but on its own does not establish that the clocks are shared.
#derive(Eq, @debug.Debug)
pub enum SelChangedClock {
  SelLogClock
  SdrRepositoryClock
}

///|
pub extend SelChangedClock with Eq::{equal, not_equal}

///|
pub extend SelChangedClock with @debug.Debug::{to_repr}

///|
/// What this single stored marker reports: no counterpart is assumed,
/// timestamps are not aligned, and neither clock is queried or changed.
#derive(Eq, @debug.Debug)
pub struct SelClockSyncMarker {
  clock : SelChangedClock
  second_of_pair : Bool
}

///|
pub extend SelClockSyncMarker with Eq::{equal, not_equal}

///|
pub extend SelClockSyncMarker with @debug.Debug::{to_repr}

///|
pub fn SelEvent::reported_clock_sync_marker(self : SelEvent) -> SelClockSyncMarker? {
  guard self.revision == 4 &&
    self.sensor_type == 0x12 &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 &&
    (self.event_data[0] & 0xcf) == 0xc5 else {
    return None
  }
  let detail = self.event_data[1]
  let clock = match detail & 0x7f {
    0 => SelLogClock
    1 => SdrRepositoryClock
    _ => return None
  }
  Some({ clock, second_of_pair: (detail & 0x80) != 0 })
}
