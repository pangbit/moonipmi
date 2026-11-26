///|
/// Compare the opaque §35.2 indicators by equality only. Missing retains
/// whichever side reported an indicator, including a reported zero.
#derive(Eq, @debug.Debug)
pub(all) enum DeviceSdrIndicatorComparison {
  Same(UInt32)
  Different(before~ : UInt32, after~ : UInt32)
  Missing(before~ : UInt32?, after~ : UInt32?)
}

///|
pub extend DeviceSdrIndicatorComparison with Eq::{equal, not_equal}

///|
pub extend DeviceSdrIndicatorComparison with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct DeviceSdrInfoComparison {
  scope : DeviceSdrCount
  before_count : Byte
  after_count : Byte
  indicator : DeviceSdrIndicatorComparison
}

///|
pub extend DeviceSdrInfoComparison with Eq::{equal, not_equal}

///|
pub extend DeviceSdrInfoComparison with @debug.Debug::{to_repr}

///|
/// Compare two saved reports for a device and LUN identified by the caller.
/// Both counts must use the same selector. Matching observations cannot
/// establish device identity or an unchanged sensor population.
pub fn DeviceSdrInfo::compare(
  self : DeviceSdrInfo,
  after : DeviceSdrInfo,
  same_device_and_lun~ : Bool,
) -> DeviceSdrInfoComparison raise ProtocolError {
  guard same_device_and_lun else {
    raise invalid(
      "declare that both Device SDR Info reports are from the same device and LUN",
    )
  }
  guard self.scope == after.scope else {
    raise invalid("Device SDR Info reports use different count scopes")
  }
  let indicator : DeviceSdrIndicatorComparison = match
    (self.change_indicator, after.change_indicator) {
    (Some(before), Some(now)) if before == now => Same(before)
    (Some(before), Some(now)) => Different(before~, after=now)
    (before, now) => Missing(before~, after=now)
  }
  {
    scope: self.scope,
    before_count: self.count,
    after_count: after.count,
    indicator,
  }
}
