///|
/// The response and SDR access declaration are independent observations.
/// The reply does not prove the two files came from the same controller.
#derive(Eq, @debug.Debug)
pub struct SavedSensorThresholds {
  record_id : Int32
  sensor_number : Byte
  declared_access : SdrThresholdAccess
  capabilities_raw : Byte
  reported : SensorThresholds
}

///|
pub extend SavedSensorThresholds with Eq::{equal, not_equal}

///|
pub extend SavedSensorThresholds with @debug.Debug::{to_repr}

///|
/// Get the reply byte only when this position is marked readable.
/// In particular an unreported byte is not replaced with zero.
pub fn SensorThresholds::reported_raw(
  self : SensorThresholds,
  level : SdrThresholdLevel,
) -> Byte? {
  if (self.readable_mask & (1 << level.mask_index())) == 0 {
    return None
  }
  Some(match level {
    LowerNoncritical => self.lower_noncritical
    LowerCritical => self.lower_critical
    LowerNonrecoverable => self.lower_nonrecoverable
    UpperNoncritical => self.upper_noncritical
    UpperCritical => self.upper_critical
    UpperNonrecoverable => self.upper_nonrecoverable
  })
}

///|
/// One saved direct LUN-0 Get Sensor Thresholds (04/27) pair and one
/// explicitly selected local Full or Compact threshold SDR (§35.9).
/// Does not fetch, change, convert, or substitute threshold values.
pub fn decode_saved_sensor_thresholds(
  sdr : Bytes,
  request : Bytes,
  reply : Bytes,
) -> SavedSensorThresholds raise ProtocolError {
  let record = decode_sdr_record(sdr)
  guard record.saved_reading_sensor() is Some(sensor) && sensor.event_type == 1 else {
    raise invalid("saved Get Sensor Thresholds requires a Full or Compact threshold SDR")
  }
  if sensor.read_support() is Some(reason) {
    raise invalid(reason)
  }
  guard request.length() == 3 && request[0] == 0x10 && request[1] == 0x27 && request[2] != 0xff else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Thresholds request")
  }
  guard request[2] == sensor.number else {
    raise invalid("saved Get Sensor Thresholds number does not match the SDR")
  }
  guard reply.length() >= 3 && reply[0] == 0x14 && reply[1] == 0x27 else {
    raise invalid("saved Get Sensor Thresholds reply header does not match")
  }
  guard reply.length() <= 10 else {
    raise invalid("saved Get Sensor Thresholds reply exceeds ten bytes")
  }
  let response = Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.sensor_thresholds()
  let capabilities_raw = record.data[6]
  {
    record_id: record.record_id,
    sensor_number: sensor.number,
    declared_access: stored_threshold_access(capabilities_raw),
    capabilities_raw,
    reported: response,
  }
}
