///|
/// Saved event status and the re-arm mode declared in the supplied SDR.
/// Neither the record nor the response establishes current state or origin.
#derive(Eq, @debug.Debug)
pub struct SavedSensorEventStatus {
  record_id : Int32
  sensor_number : Byte
  auto_rearm_declared : Bool
  flags_raw : Byte
  reported : SensorEventStatus
}

///|
pub extend SavedSensorEventStatus with Eq::{equal, not_equal}

///|
pub extend SavedSensorEventStatus with @debug.Debug::{to_repr}

///|
/// Decode a saved direct LUN-0 Get Sensor Event Status pair (04/2B,
/// §35.13) against one explicitly supplied local unshared Full/Compact SDR.
/// Re-arm mode comes from the SDR; availability and masks come from the
/// reply. No events are re-armed or derived from missing bytes.
pub fn decode_saved_sensor_event_status(
  sdr : Bytes,
  request : Bytes,
  reply : Bytes,
) -> SavedSensorEventStatus raise ProtocolError {
  let record = decode_sdr_record(sdr)
  let sensor = local_sensor_for_read(record.saved_reading_sensor(), "saved Get Sensor Event Status requires a Full or Compact SDR")
  guard request.length() == 3 && request[0] == 0x10 && request[1] == 0x2b && request[2] != 0xff else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Event Status request")
  }
  guard request[2] == sensor.number else {
    raise invalid("saved Get Sensor Event Status number does not match the SDR")
  }
  guard reply.length() >= 3 && reply[0] == 0x14 && reply[1] == 0x2b else {
    raise invalid("saved Get Sensor Event Status reply header does not match")
  }
  guard reply.length() <= 8 else {
    raise invalid("saved Get Sensor Event Status reply exceeds eight bytes")
  }
  let data = slice(reply, 3, reply.length())
  let reported = Response::{ completion_code: reply[2].to_int(), data }.sensor_event_status()
  {
    record_id: record.record_id,
    sensor_number: sensor.number,
    auto_rearm_declared: (record.data[6] & 0x40) != 0,
    flags_raw: data[0],
    reported,
  }
}
