///|
/// Decode a saved direct LUN-0 Get Device SDR Info exchange (§35.2).
/// The request selects the count scope. The reply does not repeat it.
pub fn decode_saved_device_sdr_info(
  request : Bytes,
  reply : Bytes,
) -> DeviceSdrInfo raise ProtocolError {
  let scope : DeviceSdrCount = match request {
    b"\x10\x20\x01" => DeviceRecords
    b"\x10\x20" | b"\x10\x20\x00" => LocalLunSensors
    _ => raise invalid("expected a saved direct LUN-0 Get Device SDR Info request")
  }
  guard reply.length() >= 3 && reply.length() <= 9 &&
    reply[0] == 0x14 && reply[1] == 0x20 else {
    raise invalid("expected a matching saved Get Device SDR Info reply")
  }
  Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.device_sdr_info(scope)
}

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

///|
/// Counts from a DeviceRecords report and a complete saved MDS1 chain.
#derive(Eq, @debug.Debug)
pub struct DeviceSdrChainCount {
  reported_count : Byte
  saved_count : Int32
}

///|
pub extend DeviceSdrChainCount with Eq::{equal, not_equal}

///|
pub extend DeviceSdrChainCount with @debug.Debug::{to_repr}

///|
pub fn DeviceSdrChainCount::matches(self : DeviceSdrChainCount) -> Bool {
  self.reported_count.to_int() == self.saved_count
}

///|
/// The caller declares that the report and every capture belong to one device
/// and acquisition batch. Count the records only after validating the chain
/// through its end marker. A difference alone does not establish its cause.
pub fn DeviceSdrInfo::compare_chain_count(
  self : DeviceSdrInfo,
  captures : ArrayView[Bytes],
  same_device_and_batch~ : Bool,
) -> DeviceSdrChainCount raise ProtocolError {
  guard self.scope == DeviceRecords else {
    raise invalid(
      "Device SDR chain count comparison requires a device record count",
    )
  }
  let records = decode_device_sdr_capture_chain(
    captures,
    same_device_and_batch~,
  )
  { reported_count: self.count, saved_count: records.length(), }
}
