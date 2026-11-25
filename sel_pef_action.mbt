///|
/// A standard action bit in an already recorded pre-action SEL entry.
/// These values do not run or schedule a platform event filter action.
#derive(Eq, @debug.Debug)
pub(all) enum SelPefPreparedAction {
  PefAlert
  PefPowerOff
  PefReset
  PefPowerCycle
  PefOemAction
  PefDiagnosticInterrupt
}

///|
pub extend SelPefPreparedAction with Eq::{equal, not_equal}

///|
pub extend SelPefPreparedAction with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct SelPefActionMask {
  raw : Byte
}

///|
pub extend SelPefActionMask with Eq::{equal, not_equal}

///|
pub extend SelPefActionMask with @debug.Debug::{to_repr}

///|
/// Order is by bit number, not by the order of any actions taken.
pub fn SelPefActionMask::prepared_actions(self : SelPefActionMask) -> Array[SelPefPreparedAction] {
  let kinds : Array[SelPefPreparedAction] = [
    PefAlert, PefPowerOff, PefReset, PefPowerCycle, PefOemAction, PefDiagnosticInterrupt,
  ]
  let actions : Array[SelPefPreparedAction] = []
  for index, kind in kinds {
    if (self.raw.to_int() & (1 << index)) != 0 {
      actions.push(kind)
    }
  }
  actions
}

///|
pub fn SelPefActionMask::reserved_bits(self : SelPefActionMask) -> Byte {
  self.raw & 0xc0
}

///|
/// Decode standard-tagged System Event offset 04h (IPMI Table 42-3).
/// The entry predates the reported actions, and carries no execution result.
pub fn SelEvent::prepared_pef_actions(self : SelEvent) -> SelPefActionMask? {
  if self.revision == 4 && self.sensor_type == 0x12 &&
    self.event_type == 0x6f && self.event_data.length() == 3 &&
    (self.event_data[0] & 0xcf) == 0xc4 {
    Some({ raw: self.event_data[1] })
  } else {
    None
  }
}
