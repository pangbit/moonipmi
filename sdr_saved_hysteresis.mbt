///|
/// Hysteresis declared by one threshold SDR (Sensor Capabilities bits 5:4).
pub(all) enum SdrHysteresisDeclaration {
  NoneOrUnspecified
  Readable
  ReadableSettable
  FixedCounts(SensorHysteresis)
}

///|
pub struct StoredSensorHysteresis {
  record_id : Int32
  sensor_number : Byte
  declaration : SdrHysteresisDeclaration
}

///|
/// Called after validating the Full/Compact sensor body. The IPMI tables
/// number bytes from one and include the five-byte record header.
fn sdr_hysteresis_declaration(record : SdrRecord) -> SdrHysteresisDeclaration {
  match (record.data[6].to_int() >> 4) & 3 {
    0 => NoneOrUnspecified
    1 => Readable
    2 => ReadableSettable
    _ => {
      // Tables 43-1 and 43-2: bytes 43/44 (Full), 26/27 (Compact).
      let at = if record.record_type == 1 { 37 } else { 20 }
      FixedCounts({ positive_raw: record.data[at], negative_raw: record.data[at + 1] })
    }
  }
}

///|
/// Inspect the declaration and, only for fixed hysteresis, both stored
/// directional magnitudes from a single local, unshared threshold SDR.
pub fn decode_stored_sensor_hysteresis(sdr : Bytes) -> StoredSensorHysteresis raise ProtocolError {
  let record = decode_sdr_record(sdr)
  let sensor = local_sensor_for_read(record.saved_reading_sensor(), "saved Get Sensor Hysteresis requires a Full or Compact SDR")
  guard sensor.event_type == 1 else {
    raise invalid("saved Get Sensor Hysteresis requires a threshold sensor")
  }
  {
    record_id: record.record_id,
    sensor_number: sensor.number,
    declaration: sdr_hysteresis_declaration(record),
  }
}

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
  let stored = decode_stored_sensor_hysteresis(sdr)
  guard stored.declaration is (Readable | ReadableSettable) else {
    raise invalid("SDR does not declare readable sensor hysteresis")
  }
  guard request.length() == 4 && request[0] == 0x10 && request[1] == 0x25 && request[3] == 0xff else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Hysteresis request")
  }
  guard request[2] == stored.sensor_number else {
    raise invalid("saved Get Sensor Hysteresis number does not match the SDR")
  }
  guard reply.length() >= 3 && reply.length() <= 5 && reply[0] == 0x14 && reply[1] == 0x25 else {
    raise invalid("expected a saved direct LUN-0 Get Sensor Hysteresis reply")
  }
  let reported = Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.sensor_hysteresis()
  { record_id: stored.record_id, sensor_number: stored.sensor_number, reported }
}
