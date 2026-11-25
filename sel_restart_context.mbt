///|
/// Explicitly tagged System Restart details from a historical record. The
/// channel byte is a recorded value only, never a route or an authentication
/// context, and the cause is not the current controller's last restart.
#derive(Eq, @debug.Debug)
pub struct SelRestartContext {
  cause_raw : Byte?
  channel_raw : Byte?
}

///|
pub extend SelRestartContext with Eq::{equal, not_equal}

///|
pub extend SelRestartContext with @debug.Debug::{to_repr}

///|
/// Reserved upper bits are not cleared to obtain a seemingly valid cause.
pub fn SelRestartContext::cause_label(self : SelRestartContext) -> String? {
  guard self.cause_raw is Some(raw) && raw < 16 else { return None }
  restart_cause_description(raw.to_int())
}

///|
/// Decode only the System Restart offset 07h in sensor type 1Dh, with
/// independent standard tags for Event Data 2 and 3 (IPMI Table 42-3).
pub fn SelEvent::restart_context(self : SelEvent) -> SelRestartContext? {
  guard self.revision == 4 && self.sensor_type == 0x1d &&
    self.event_type == 0x6f && self.event_data.length() == 3 else {
    return None
  }
  let tag = self.event_data[0]
  guard (tag & 15) == 7 else { return None }
  let cause_raw = if (tag & 0xc0) == 0xc0 { Some(self.event_data[1]) } else { None }
  let channel_raw = if (tag & 0x30) == 0x30 { Some(self.event_data[2]) } else { None }
  if cause_raw is None && channel_raw is None { None } else { Some({ cause_raw, channel_raw }) }
}
