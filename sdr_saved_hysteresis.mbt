///|
/// The selected threshold SDR and the two raw counts from a saved §35.7 reply.
pub struct SavedSensorHysteresis {
  record_id : Int32
  sensor_number : Byte
  reported : SensorHysteresis
}

///|
/// Match one local Full or unshared Compact threshold SDR to a direct LUN-0
/// Get Sensor Hysteresis request. The reply has no sensor number of its own.
pub fn decode_saved_sensor_hysteresis(
  sdr : Bytes,
  request : Bytes,
  reply : Bytes,
) -> SavedSensorHysteresis raise ProtocolError {
  let record = decode_sdr_record(sdr)
  let sensor = local_sensor_for_read(record, "saved Get Sensor Hysteresis requires a Full or Compact SDR")
  guard sensor.event_type == 1 else {
    raise invalid("saved Get Sensor Hysteresis requires a threshold sensor")
  }
  let access = (record.data[6].to_int() >> 4) & 3
  guard access == 1 || access == 2 else {
    raise invalid("SDR does not declare readable sensor hysteresis")
  }
  guard request.length() == 4 && request[0] == 0x10 && request[1] == 0x25 && request[3] == 0xff else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Hysteresis request")
  }
  guard request[2] == sensor.number else {
    raise invalid("saved Get Sensor Hysteresis number does not match the SDR")
  }
  guard reply.length() >= 3 && reply.length() <= 5 && reply[0] == 0x14 && reply[1] == 0x25 else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Hysteresis reply")
  }
  let reported = Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.sensor_hysteresis()
  { record_id: record.record_id, sensor_number: sensor.number, reported }
}
