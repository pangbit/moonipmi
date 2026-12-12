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
fn SdrRecord::saved_reading_sensor(self : SdrRecord) -> SdrSensor? raise ProtocolError {
  let at = match self.record_type {
    1 => 42
    2 => 26
    _ => return None
  }
  guard self.data.length() > at else { return self.sensor() }
  let code = self.data[at].to_int()
  let encoding = code >> 6
  guard (encoding == 1 || encoding == 2) && (code & 31) != 0 else {
    return self.sensor()
  }
  // Packed IDs count characters. Never retry a malformed field as a byte count.
  let format : SdrPackedNameFormat = if encoding == 1 { BcdPlus } else { Ascii6 }
  guard self.packed_name_field(format~) is Some((_, raw_name)) else {
    raise invalid("invalid SDR sensor ID length")
  }
  Some(self.sensor_with_name(encoding, raw_name))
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
  guard record.saved_reading_sensor() is Some(sensor) else {
    raise invalid("saved Get Sensor Reading requires a Full or Compact Sensor SDR")
  }
  if sensor.read_support() is Some(reason) {
    raise invalid(reason)
  }
  let number = saved_sensor_reading_number(request)
  guard number == sensor.number else {
    raise invalid("saved Get Sensor Reading number does not match the SDR")
  }
  saved_sensor_reading_from_response(record.record_id, sensor, saved_sensor_reading_response(reply))
}

///|
fn saved_sensor_reading_number(request : Bytes) -> Byte raise ProtocolError {
  guard request.length() == 3 && request[0] == 0x10 && request[1] == 0x2d && request[2] != 0xff else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Reading request")
  }
  request[2]
}

///|
fn saved_sensor_reading_response(reply : Bytes) -> Response raise ProtocolError {
  guard reply.length() >= 3 && reply[0] == 0x14 && reply[1] == 0x2d else {
    raise invalid("saved Get Sensor Reading reply header does not match")
  }
  guard reply.length() <= 7 else {
    raise invalid("saved Get Sensor Reading reply exceeds seven bytes")
  }
  { completion_code: reply[2].to_int(), data: slice(reply, 3, reply.length()) }
}

///|
fn saved_sensor_reading_from_response(
  record_id : Int32,
  sensor : SdrSensor,
  response : Response,
) -> SavedSensorReading raise ProtocolError {
  let response_data = response.data
  let reading = response.sensor_reading()
  guard sensor.event_type != 1 || response_data.length() != 4 || response_data[3] == 0 else {
    raise invalid("saved threshold reading has a nonzero discrete-only status byte")
  }
  { record_id, sensor, reading, response_data }
}

///|
/// A derived value using only the explicitly supplied factor reply.
#derive(Eq, @debug.Debug)
pub struct SavedSensorDynamicValue {
  value : Double
  factors : SensorReadingFactors
}

///|
pub extend SavedSensorDynamicValue with Eq::{equal, not_equal}

///|
pub extend SavedSensorDynamicValue with @debug.Debug::{to_repr}

///|
/// Apply one saved direct, LUN-0 Get Sensor Reading Factors pair
/// (IPMI §35.5/§36.2) to the matching raw sample of a 0x70 Full analog
/// threshold sensor. A matching selector is not proof of shared origin.
/// The next-reading byte is retained but never followed or used to substitute.
pub fn SavedSensorReading::with_saved_factors(
  self : SavedSensorReading,
  request : Bytes,
  reply : Bytes,
) -> SavedSensorDynamicValue raise ProtocolError {
  let sensor = self.sensor
  guard sensor.record_type == 1 && sensor.event_type == 1 &&
    sensor.analog_format != 3 && sensor.conversion is Some(conversion) &&
    conversion.linearization == 0x70 else {
    raise invalid("saved reading factors require a standard 0x70 Full analog threshold sensor")
  }
  guard self.reading.usable_raw_reading() is Some(sample) else {
    raise invalid("saved reading has no available scanned sample to apply factors")
  }
  guard request.length() == 4 && request[0] == 0x10 && request[1] == 0x23 else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Reading Factors request")
  }
  let raw = sample.to_byte()
  guard request[2] == sensor.number && request[3] == raw else {
    raise invalid("saved reading factor sensor number or raw sample does not match")
  }
  guard reply.length() >= 3 && reply[0] == 0x14 && reply[1] == 0x23 else {
    raise invalid("saved Get Sensor Reading Factors reply header does not match")
  }
  guard reply.length() <= 10 else {
    raise invalid("saved Get Sensor Reading Factors reply exceeds ten bytes")
  }
  let factors = Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.sensor_reading_factors()
  let value = value_with_reading_factors(sensor, factors, raw)
  guard value.is_finite() else { raise invalid("saved dynamic sensor value is out of range") }
  { value, factors }
}
