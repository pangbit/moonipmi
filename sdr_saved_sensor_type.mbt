///|
/// Classification declared by one saved SDR and reported in a Get Sensor Type reply.
pub struct SavedSensorType {
  record_id : Int32
  declared : SdrSensor
  reported : SensorTypeInfo
}

///|
/// Compare the two classification codes using the decoded seven-bit event type.
pub fn SavedSensorType::matches_sdr(self : SavedSensorType) -> Bool {
  self.declared.sensor_type == self.reported.sensor_type.to_int() &&
  self.declared.event_type == self.reported.event_type.to_int()
}

///|
/// Match the request's sensor number against one explicitly supplied local,
/// unshared Full or Compact SDR. The reply itself does not carry a sensor number.
pub fn decode_saved_sensor_type(
  sdr : Bytes,
  request : Bytes,
  reply : Bytes,
) -> SavedSensorType raise ProtocolError {
  let record = decode_sdr_record(sdr)
  let declared = local_sensor_for_read(record.saved_reading_sensor(), "saved Get Sensor Type requires a Full or Compact SDR")
  guard request.length() == 3 && request[0] == 0x10 && request[1] == 0x2f else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Type request")
  }
  guard request[2] == declared.number else {
    raise invalid("saved Get Sensor Type number does not match the SDR")
  }
  guard reply.length() >= 3 && reply.length() <= 5 && reply[0] == 0x14 && reply[1] == 0x2f else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Type reply")
  }
  let reported = Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.sensor_type_info()
  { record_id: record.record_id, declared, reported }
}
