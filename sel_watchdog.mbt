///|
fn legacy_watchdog_event_description(offset : Int32) -> String? {
  // The deprecated 11h table is not an alias for the Watchdog 2 table.
  [
    "Legacy BIOS watchdog reset reported",
    "Legacy OS watchdog reset reported",
    "Legacy OS watchdog shutdown reported",
    "Legacy OS watchdog power-down reported",
    "Legacy OS watchdog power cycle reported",
    "Legacy OS watchdog diagnostic NMI reported",
    "Legacy OS watchdog expiry reported (status only)",
    "Legacy OS watchdog pre-timeout interrupt reported (non-NMI)",
  ].get(offset)
}

///|
fn watchdog2_event_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1, Watchdog 2 sensor type 0x23.
  match offset {
    0 => Some("Watchdog expired without action or interrupt")
    1 => Some("Watchdog hard reset reported")
    2 => Some("Watchdog power-down reported")
    3 => Some("Watchdog power cycle reported")
    8 => Some("Watchdog timer interrupt reported")
    _ => None
  }
}

///|
/// Stored details when a standard Watchdog 2 event tags Event Data 2.
/// Codes may be reserved; this is not the current watchdog configuration.
#derive(Eq, @debug.Debug)
pub struct SelWatchdogContext {
  interrupt_code : Byte
  timer_use_code : Byte
}

///|
pub extend SelWatchdogContext with Eq::{equal, not_equal}

///|
pub extend SelWatchdogContext with @debug.Debug::{to_repr}

///|
pub fn SelWatchdogContext::interrupt_label(self : SelWatchdogContext) -> String? {
  match self.interrupt_code {
    0 => Some("none")
    1 => Some("SMI")
    2 => Some("NMI")
    3 => Some("message interrupt")
    0x0f => Some("unspecified")
    _ => None
  }
}

///|
pub fn SelWatchdogContext::timer_use_label(self : SelWatchdogContext) -> String? {
  match self.timer_use_code {
    1 => Some("BIOS FRB2")
    2 => Some("BIOS/POST")
    3 => Some("loading the OS")
    4 => Some("system-management software or OS")
    5 => Some("OEM use (not interpreted)")
    0x0f => Some("unspecified")
    _ => None
  }
}

///|
pub fn SelEvent::watchdog2_context(self : SelEvent) -> SelWatchdogContext? {
  guard self.revision == 4 &&
    self.sensor_type == 0x23 &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 else {
    return None
  }
  let first = self.event_data[0]
  guard (first & 0xc0) == 0xc0 &&
    watchdog2_event_description((first & 15).to_int()) is Some(_) else {
    return None
  }
  let detail = self.event_data[1]
  Some({ interrupt_code: detail >> 4, timer_use_code: detail & 15 })
}
