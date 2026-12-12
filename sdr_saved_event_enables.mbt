///|
/// The selected SDR and the event-enable settings in a saved §35.11 reply.
pub struct SavedSensorEventEnables {
  record_id : Int32
  sensor_number : Byte
  reported : SensorEventEnables
}

///|
/// Match one saved direct LUN-0 Get Sensor Event Enable request to a local,
/// unshared Full or Compact sensor SDR. Mask bytes come only from the reply.
pub fn decode_saved_sensor_event_enables(
  sdr : Bytes,
  request : Bytes,
  reply : Bytes,
) -> SavedSensorEventEnables raise ProtocolError {
  let record = decode_sdr_record(sdr)
  let sensor = local_sensor_for_read(record.saved_reading_sensor(), "saved Get Sensor Event Enable requires a Full or Compact SDR")
  guard request.length() == 3 && request[0] == 0x10 && request[1] == 0x29 else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Event Enable request")
  }
  guard request[2] == sensor.number else {
    raise invalid("saved Get Sensor Event Enable number does not match the SDR")
  }
  guard reply.length() >= 3 && reply.length() <= 8 && reply[0] == 0x14 && reply[1] == 0x29 else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Event Enable reply")
  }
  let reported = Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.sensor_event_enables()
  { record_id: record.record_id, sensor_number: sensor.number, reported }
}
