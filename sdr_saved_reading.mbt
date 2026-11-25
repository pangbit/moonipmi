///|
/// Saved, header-consistent Get Sensor Reading data and the explicitly
/// supplied SDR. A matching number is not proof of controller or capture
/// identity. The reply below does not include the headers or completion byte.
#derive(Eq, @debug.Debug)
pub struct SavedSensorReading {
  record_id : Int32
  sensor : SdrSensor
  reading : SensorReading
  response_data : Bytes
}

///|
pub extend SavedSensorReading with Eq::{equal, not_equal}

///|
pub extend SavedSensorReading with @debug.Debug::{to_repr}

///|
/// Known standardized threshold or discrete bits only. Raw status bytes
/// remain accessible even when the event/reading type is not interpreted.
pub fn SavedSensorReading::reported_state(self : SavedSensorReading) -> SensorState? {
  let kind = self.sensor.event_type
  if (kind >= 1 && kind <= 0x0c) || kind == 0x6f {
    Some(self.sensor.state(self.reading))
  } else {
    None
  }
}

///|
/// Only supported static Full analog threshold conversion; no dynamic query.
pub fn SavedSensorReading::interpreted_value(self : SavedSensorReading) -> SensorValue {
  self.sensor.value(self.reading)
}

///|
/// Read exactly one saved SDR, plus two direct LUN-0 logical messages for
/// Get Sensor Reading (IPMI Table 35-15). No transport address, sequence,
/// checksum or device I/O is part of this format.
pub fn decode_saved_sensor_reading(
  sdr : Bytes,
  request : Bytes,
  reply : Bytes,
) -> SavedSensorReading raise ProtocolError {
  let record = decode_sdr_record(sdr)
  guard record.sensor() is Some(sensor) else {
    raise invalid("saved Get Sensor Reading requires a Full or Compact Sensor SDR")
  }
  if sensor.read_support() is Some(reason) {
    raise invalid(reason)
  }
  guard request.length() == 3 && request[0] == 0x10 && request[1] == 0x2d && request[2] != 0xff else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Reading request")
  }
  guard request[2] == sensor.number else {
    raise invalid("saved Get Sensor Reading number does not match the SDR")
  }
  guard reply.length() >= 3 && reply[0] == 0x14 && reply[1] == 0x2d else {
    raise invalid("saved Get Sensor Reading reply header does not match")
  }
  guard reply.length() <= 7 else {
    raise invalid("saved Get Sensor Reading reply exceeds seven bytes")
  }
  let response_data = slice(reply, 3, reply.length())
  let reading = Response::{ completion_code: reply[2].to_int(), data: response_data }.sensor_reading()
  guard sensor.event_type != 1 || response_data.length() != 4 || response_data[3] == 0 else {
    raise invalid("saved threshold reading has a nonzero discrete-only status byte")
  }
  { record_id: record.record_id, sensor, reading, response_data }
}
