///|
/// Threshold access as declared by one saved Full Sensor SDR. It is not
/// a current capability probe or a permission decision.
#derive(Eq, @debug.Debug)
pub(all) enum SdrThresholdAccess {
  NoAccess
  Readable
  ReadableSettable
  FixedUnreadable
}

///|
pub extend SdrThresholdAccess with Eq::{equal, not_equal}

///|
pub extend SdrThresholdAccess with @debug.Debug::{to_repr}

///|
fn stored_threshold_access(capabilities : Byte) -> SdrThresholdAccess {
  match (capabilities >> 2) & 3 {
    0 => NoAccess
    1 => Readable
    2 => ReadableSettable
    _ => FixedUnreadable
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum SdrThresholdLevel {
  LowerNoncritical
  LowerCritical
  LowerNonrecoverable
  UpperNoncritical
  UpperCritical
  UpperNonrecoverable
}

///|
pub extend SdrThresholdLevel with Eq::{equal, not_equal}

///|
pub extend SdrThresholdLevel with @debug.Debug::{to_repr}

///|
fn SdrThresholdLevel::mask_index(self : SdrThresholdLevel) -> Int32 {
  match self {
    LowerNoncritical => 0
    LowerCritical => 1
    LowerNonrecoverable => 2
    UpperNoncritical => 3
    UpperCritical => 4
    UpperNonrecoverable => 5
  }
}

///|
/// A byte declared fixed or used for initialization; neither is a live value.
#derive(Eq, @debug.Debug)
pub(all) enum SdrThresholdValue {
  StoredFixed(Byte)
  StoredInitial(Byte)
}

///|
pub extend SdrThresholdValue with Eq::{equal, not_equal}

///|
pub extend SdrThresholdValue with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct SdrThresholdDeclaration {
  comparison_status_declared : Bool
  readable_declared : Bool
  settable_declared : Bool
  stored_raw : Byte
  value : SdrThresholdValue?
}

///|
pub extend SdrThresholdDeclaration with Eq::{equal, not_equal}

///|
pub extend SdrThresholdDeclaration with @debug.Debug::{to_repr}

///|
/// Retains the unfiltered masks and the six bytes in their SDR order
/// (upper nonrecoverable through lower noncritical).
#derive(Eq, @debug.Debug)
pub struct SdrThresholdDeclarations {
  access : SdrThresholdAccess
  initialization_raw : Byte
  capabilities_raw : Byte
  assertion_mask_raw : Int32
  deassertion_mask_raw : Int32
  access_mask_raw : Int32
  thresholds_raw : Bytes
}

///|
pub extend SdrThresholdDeclarations with Eq::{equal, not_equal}

///|
pub extend SdrThresholdDeclarations with @debug.Debug::{to_repr}

///|
/// Recorded event message control mode, not current enablement.
#derive(Eq, @debug.Debug)
pub(all) enum StoredThresholdEventControl {
  PerThresholdEvent
  EntireSensorOnly
  GlobalDisableOnly
  NoEventMessages
}

///|
pub extend StoredThresholdEventControl with Eq::{equal, not_equal}

///|
pub extend StoredThresholdEventControl with @debug.Debug::{to_repr}

///|
/// Separate mask bits for an offset's comparison direction. These are
/// declarations, not a current mask, event or delivered notification.
#derive(Eq, @debug.Debug)
pub struct StoredThresholdEventMask {
  assert_going_low : Bool
  assert_going_high : Bool
  deassert_going_low : Bool
  deassert_going_high : Bool
}

///|
pub extend StoredThresholdEventMask with Eq::{equal, not_equal}

///|
pub extend StoredThresholdEventMask with @debug.Debug::{to_repr}

///|
pub fn SdrThresholdDeclarations::event_control(
  self : SdrThresholdDeclarations,
) -> StoredThresholdEventControl {
  match self.capabilities_raw & 3 {
    0 => PerThresholdEvent
    1 => EntireSensorOnly
    2 => GlobalDisableOnly
    _ => NoEventMessages
  }
}

///|
/// Report the given threshold's four bits from the saved masks independently
/// of control mode. Upper bits for comparison reporting are not event bits.
pub fn SdrThresholdDeclarations::event_mask(
  self : SdrThresholdDeclarations,
  level : SdrThresholdLevel,
) -> StoredThresholdEventMask {
  let low = 1 << (2 * level.mask_index())
  let high = low << 1
  {
    assert_going_low: (self.assertion_mask_raw & low) != 0,
    assert_going_high: (self.assertion_mask_raw & high) != 0,
    deassert_going_low: (self.deassertion_mask_raw & low) != 0,
    deassert_going_high: (self.deassertion_mask_raw & high) != 0,
  }
}

///|
pub fn SdrThresholdDeclarations::threshold(
  self : SdrThresholdDeclarations,
  level : SdrThresholdLevel,
) -> SdrThresholdDeclaration {
  let at = level.mask_index()
  let comparison_mask = if at < 3 { self.assertion_mask_raw } else { self.deassertion_mask_raw }
  let comparison_status_declared = (comparison_mask & (1 << (12 + at % 3))) != 0
  let readable_bit = (self.access_mask_raw & (1 << at)) != 0
  let settable_bit = (self.access_mask_raw & (1 << (at + 8))) != 0
  let readable_declared = readable_bit && (self.access is Readable || self.access is ReadableSettable)
  let settable_declared = settable_bit && self.access is ReadableSettable
  let stored_raw = self.thresholds_raw[5 - at]
  let value = if self.access is FixedUnreadable && readable_bit {
    Some(StoredFixed(stored_raw))
  } else if settable_declared && (self.initialization_raw & 0x10) != 0 {
    Some(StoredInitial(stored_raw))
  } else {
    None
  }
  { comparison_status_declared, readable_declared, settable_declared, stored_raw, value }
}

///|
/// IPMI Table 43-1: report independent comparison, access and initialization
/// declarations from one Full threshold SDR. Discrete masks are not thresholds.
pub fn SdrRecord::stored_threshold_declarations(
  self : SdrRecord,
) -> SdrThresholdDeclarations? raise ProtocolError {
  guard self.record_type == 1 && self.saved_reading_sensor() is Some(sensor) && sensor.event_type == 1 else {
    return None
  }
  let d = self.data
  Some({
    access: stored_threshold_access(d[6]),
    initialization_raw: d[5],
    capabilities_raw: d[6],
    assertion_mask_raw: u16(d, 9),
    deassertion_mask_raw: u16(d, 11),
    access_mask_raw: u16(d, 13),
    thresholds_raw: slice(d, 31, 37),
  })
}
