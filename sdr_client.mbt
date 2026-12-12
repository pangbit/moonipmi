///|
/// SDR Repository Info (§33.9); timestamps are raw IPMI seconds, not local time.
#derive(Eq, @debug.Debug)
pub struct SdrRepositoryInfo {
  version : Int32
  record_count : Int32
  free_space : Int32
  last_addition : UInt32
  last_erase : UInt32
  operations : Int32
}

///|
pub extend SdrRepositoryInfo with Eq::{equal, not_equal}

///|
pub extend SdrRepositoryInfo with @debug.Debug::{to_repr}

///|
/// Free space as reported by the central SDR repository (Table 33-3).
#derive(Eq, @debug.Debug)
pub(all) enum SdrRepositoryFreeSpace {
  Full
  ExactBytes(Int32)
  AtLeastBytes(Int32)
  Unspecified
}

///|
pub extend SdrRepositoryFreeSpace with Eq::{equal, not_equal}

///|
pub extend SdrRepositoryFreeSpace with @debug.Debug::{to_repr}

///|
pub fn SdrRepositoryInfo::reported_free_space(self : SdrRepositoryInfo) -> SdrRepositoryFreeSpace {
  match self.free_space {
    0 => Full
    0xfffe => AtLeastBytes(65534)
    0xffff => Unspecified
    value => ExactBytes(value)
  }
}

///|
/// A set bit reports that an SDR could not be written for lack of space.
pub fn SdrRepositoryInfo::overflow_reported(self : SdrRepositoryInfo) -> Bool {
  (self.operations & 0x80) != 0
}

///|
fn command_data(
  response : Response,
  command : String,
) -> Bytes raise ProtocolError {
  guard response.completion_code == 0 else {
    raise command_completion_error(command, response.completion_code)
  }
  response.data
}

///|
fn command_completion_error(command : String, code : Int32) -> ProtocolError {
  invalid("\{command} failed (completion code \{code})")
}

///|
pub fn Response::sdr_repository_info(
  self : Response,
) -> SdrRepositoryInfo raise ProtocolError {
  let d = command_data(self, "Get SDR Repository Info")
  guard d.length() == 14 else {
    raise invalid("SDR Repository Info must contain 14 bytes")
  }
  guard d[0] == 0x51 || d[0] == 0x02 else {
    raise invalid("unsupported SDR repository version")
  }
  {
    version: d[0].to_int(),
    record_count: u16(d, 1),
    free_space: u16(d, 3),
    last_addition: u32(d, 5),
    last_erase: u32(d, 9),
    operations: d[13].to_int(),
  }
}

///|
pub async fn Client::sdr_repository_info(self : Client) -> SdrRepositoryInfo {
  self.exchange(0x0a, 0x20, b"").sdr_repository_info()
}

///|
/// Allocation units are separate from the count, byte size and free space
/// reported by the basic repository info. Unspecified fields remain absent.
#derive(Eq, @debug.Debug)
pub struct SdrAllocationInfo {
  possible_units : Int32?
  unit_bytes : Int32?
  free_units : Int32
  largest_free_units : Int32
  max_record_units : Int32
}

///|
pub extend SdrAllocationInfo with Eq::{equal, not_equal}

///|
pub extend SdrAllocationInfo with @debug.Debug::{to_repr}

///|
pub fn Response::sdr_allocation_info(self : Response) -> SdrAllocationInfo raise ProtocolError {
  let data = command_data(self, "Get SDR Repository Allocation Info")
  guard data.length() == 9 else {
    raise invalid("Get SDR Repository Allocation Info payload must contain 9 bytes")
  }
  let units = u16(data, 0)
  let size = u16(data, 2)
  {
    possible_units: if units == 0 { None } else { Some(units) },
    unit_bytes: if size == 0 { None } else { Some(size) },
    free_units: u16(data, 4),
    largest_free_units: u16(data, 6),
    max_record_units: data[8].to_int(),
  }
}

///|
/// Query allocation information only when base repository info advertises it.
pub async fn Client::sdr_repository_allocation(self : Client) -> SdrAllocationInfo? {
  let info = self.sdr_repository_info()
  if (info.operations & 1) == 0 {
    None
  } else {
    Some(self.exchange(0x0a, 0x21, b"").sdr_allocation_info())
  }
}

///|
pub fn Response::sdr_clock_time(self : Response) -> UInt32 raise ProtocolError {
  let data = command_data(self, "Get SDR Repository Time")
  guard data.length() == 4 else {
    raise invalid("Get SDR Repository Time payload must contain 4 bytes")
  }
  u32(data, 0)
}

///|
/// Read the SDR repository clock (§33.17), without querying or substituting SEL.
pub async fn Client::sdr_clock_time(self : Client) -> UInt32 {
  self.exchange(0x0a, 0x28, b"").sdr_clock_time()
}

///|
/// Device SDR counts and sensor counts describe different scopes (§35.2).
#derive(Eq, @debug.Debug)
pub(all) enum DeviceSdrCount {
  LocalLunSensors
  DeviceRecords
}

///|
pub extend DeviceSdrCount with Eq::{equal, not_equal}

///|
pub extend DeviceSdrCount with @debug.Debug::{to_repr}

///|
/// Change indicator, when present, is an opaque counter or timestamp.
#derive(Eq, @debug.Debug)
pub struct DeviceSdrInfo {
  scope : DeviceSdrCount
  count : Byte
  lun_mask : Byte
  change_indicator : UInt32?
}

///|
pub extend DeviceSdrInfo with Eq::{equal, not_equal}

///|
pub extend DeviceSdrInfo with @debug.Debug::{to_repr}

///|
pub fn Response::device_sdr_info(
  self : Response,
  scope : DeviceSdrCount,
) -> DeviceSdrInfo raise ProtocolError {
  let data = command_data(self, "Get Device SDR Info")
  guard data.length() >= 2 else {
    raise invalid("Get Device SDR Info payload must contain count and flags")
  }
  let dynamic = (data[1] & 0x80) != 0
  let change_indicator = if dynamic {
    guard data.length() == 6 else {
      raise invalid("dynamic Device SDR Info payload must contain 6 bytes")
    }
    Some(u32(data, 2))
  } else {
    guard data.length() == 2 else {
      raise invalid("static Device SDR Info payload must contain 2 bytes")
    }
    None
  }
  { scope, count: data[0], lun_mask: data[1] & 0x0f, change_indicator }
}

///|
/// Query only the directly addressed device. This client addresses LUN 0.
pub async fn Client::device_sdr_info(
  self : Client,
  scope : DeviceSdrCount,
) -> DeviceSdrInfo {
  let data = match scope {
    LocalLunSensors => b""
    DeviceRecords => b"\x01"
  }
  self.exchange(0x04, 0x20, data).device_sdr_info(scope)
}

///|
/// One complete Device SDR. The next ID is information only, not a traversal.
#derive(Eq, @debug.Debug)
pub struct DeviceSdrRecord {
  record : SdrRecord
  next_record_id : Int32?
}

///|
pub extend DeviceSdrRecord with Eq::{equal, not_equal}

///|
pub extend DeviceSdrRecord with @debug.Debug::{to_repr}

///|
fn check_device_sdr_id(id : Int32) -> Unit raise ProtocolError {
  guard id >= 0 && id < 0xffff else {
    raise invalid("expected Device SDR record ID in 0..65534 (0 selects first)")
  }
}

///|
pub fn Response::device_sdr_record(
  self : Response,
  requested_id : Int32,
) -> DeviceSdrRecord raise ProtocolError {
  check_device_sdr_id(requested_id)
  let data = command_data(self, "Get Device SDR")
  guard data.length() >= 2 else {
    raise invalid("Get Device SDR payload is missing the next-record ID")
  }
  let next = u16(data, 0)
  let record = decode_sdr_record(slice(data, 2, data.length()))
  guard record.record_id != 0xffff &&
    (requested_id == 0 || requested_id == record.record_id) else {
    raise invalid("Device SDR record identity mismatch")
  }
  { record, next_record_id: if next == 0xffff { None } else { Some(next) } }
}

///|
fn sdr_request(
  reservation : Int32,
  id : Int32,
  offset : Int32,
  count : Int32,
) -> Bytes {
  Bytes::from_array([
    byte(reservation),
    byte(reservation >> 8),
    byte(id),
    byte(id >> 8),
    byte(offset),
    byte(count),
  ])
}

///|
/// A five-byte repository header. Body size is advertised; no body was read.
#derive(Eq, @debug.Debug)
pub struct SdrRepositoryHeader {
  record_id : Int32
  next_record_id : Int32?
  version : Byte
  record_type : Byte
  body_bytes : Byte
}

///|
pub extend SdrRepositoryHeader with Eq::{equal, not_equal}

///|
pub extend SdrRepositoryHeader with @debug.Debug::{to_repr}

///|
fn check_sdr_repository_header_selector(id : Int32) -> Unit raise ProtocolError {
  guard id >= 0 && id <= 0xffff else {
    raise invalid("expected SDR record selector in 0..65535")
  }
}

///|
pub fn Response::sdr_repository_header(
  self : Response,
  requested_id : Int32,
) -> SdrRepositoryHeader raise ProtocolError {
  check_sdr_repository_header_selector(requested_id)
  let data = command_data(self, "Get SDR")
  guard data.length() == 7 else {
    raise invalid("Get SDR header reply must contain next ID and 5 header bytes")
  }
  let next = u16(data, 0)
  let id = u16(data, 2)
  let selector_matches = match requested_id {
    0 => true
    0xffff => next == 0xffff
    expected => id == expected
  }
  guard id != 0xffff && selector_matches else {
    raise invalid("SDR repository header identity mismatch")
  }
  guard data[4] == 0x51 else { raise invalid("unsupported SDR record version") }
  {
    record_id: id,
    next_record_id: if next == 0xffff { None } else { Some(next) },
    version: data[4],
    record_type: data[5],
    body_bytes: data[6],
  }
}

///|
/// Check the central repository version, then read just one record header
/// (§33.12). Zero selects first; 0xffff selects last. None denotes an empty
/// repository. No reservation, record body, traversal or Device SDR fallback.
pub async fn Client::sdr_repository_header(
  self : Client,
  id : Int32,
) -> SdrRepositoryHeader? {
  check_sdr_repository_header_selector(id)
  let info = self.sdr_repository_info()
  if info.record_count == 0 {
    None
  } else {
    Some(
      self.exchange(0x0a, 0x23, sdr_request(0, id, 0, 5)).sdr_repository_header(
        id,
      ),
    )
  }
}

///|
/// Get exactly one complete Device SDR (§35.3) from the addressed device.
/// No reservation, partial reads, measurement, discovery, or fallback.
pub async fn Client::device_sdr_record(self : Client, id : Int32) -> DeviceSdrRecord {
  check_device_sdr_id(id)
  self.exchange(0x04, 0x21, sdr_request(0, id, 0, 0xff)).device_sdr_record(id)
}

///|
/// Read the directly addressed device's advertised Device SDR inventory in
/// next-record order (§§35.2–35.4). The device record count bounds the
/// traversal to 255 records. The count, LUN mask and raw population indicator
/// must agree before and after the reads. Callers can apply an overall timeout.
pub async fn Client::device_sdr_records(self : Client) -> Array[SdrRecord] {
  let identity = self.read(GetDeviceId).device_id()
  guard identity.provides_device_sdrs else {
    raise invalid("target does not advertise Device SDRs")
  }
  let before = self.device_sdr_info(DeviceRecords)
  if before.count == 0 {
    return []
  }
  let records = self.read_partial_sdrs(before.count.to_int(), device=true)
  guard self.device_sdr_info(DeviceRecords) == before else {
    raise invalid("Device SDR Info changed during collection")
  }
  records
}

///|
fn sdr_chunk(
  response : Response,
  count : Int32,
  label~ : String = "Get SDR",
) -> (Int32, Bytes) raise ProtocolError {
  let d = command_data(response, label)
  guard d.length() == 2 + count else {
    raise invalid("\{label} chunk length mismatch")
  }
  (u16(d, 0), slice(d, 2, d.length()))
}

///|
/// Read the SDR repository with a reservation and bounded 16-byte partial reads.
/// Does not rebuild an empty repository, retry lost reservations, or use Device
/// SDRs/bridging. Records are returned only after complete, consistent traversal.
/// max_records defaults to 1024, allowed range 1..4096. Each exchange uses the
/// client's timeout; callers can apply an overall async timeout if needed.
pub async fn Client::sdr_records(
  self : Client,
  max_records~ : Int32 = 1024,
) -> Array[SdrRecord] {
  guard max_records >= 1 && max_records <= 4096 else {
    raise invalid("SDR record limit must be in 1..4096")
  }
  let info = self.sdr_repository_info()
  guard info.record_count <= max_records else {
    raise invalid("SDR repository exceeds record limit")
  }
  if info.record_count == 0 {
    return []
  }
  guard (info.operations & 2) != 0 else {
    raise invalid("SDR reservation support is required for partial reads")
  }
  self.read_partial_sdrs(info.record_count, device=false)
}

///|
async fn Client::read_partial_sdrs(
  self : Client,
  record_count : Int32,
  device~ : Bool,
) -> Array[SdrRecord] {
  let (netfn, command, reservation_label, read_label) = if device {
    (0x04, 0x21, "Reserve Device SDR Repository", "Get Device SDR")
  } else {
    (0x0a, 0x23, "Reserve SDR Repository", "Get SDR")
  }
  let reserved = command_data(
    self.exchange(netfn, 0x22, b""),
    reservation_label,
  )
  guard reserved.length() == 2 && u16(reserved, 0) != 0 else {
    raise invalid("invalid SDR reservation ID")
  }
  let reservation = u16(reserved, 0)
  let header_reservation = if device { 0 } else { reservation }
  let result : Array[SdrRecord] = []
  let seen : Map[Int32, Bool] = Map([])
  let mut id = 0
  while id != 0xffff {
    guard result.length() < record_count else {
      raise invalid("SDR record count changed or chain is cyclic")
    }
    let (next, header) = sdr_chunk(
      self.exchange(netfn, command, sdr_request(header_reservation, id, 0, 5)),
      5,
      label=read_label,
    )
    let actual_id = u16(header, 0)
    // Zero selects the first record and cannot continue a traversal.
    guard next != 0 else { raise invalid("invalid next SDR record ID") }
    guard actual_id != 0xffff &&
      (id == 0 || actual_id == id) &&
      !seen.contains(actual_id) else {
      raise invalid("SDR record identity mismatch or repeated record")
    }
    seen[actual_id] = true
    let data = header.to_array()
    let length = 5 + header[4].to_int()
    while data.length() < length {
      let offset = data.length()
      let count = (length - offset).min(16)
      let (chunk_next, chunk) = sdr_chunk(
        self.exchange(
          netfn,
          command,
          sdr_request(reservation, actual_id, offset, count),
        ),
        count,
        label=read_label,
      )
      guard chunk_next == next else {
        raise invalid("SDR next-record ID changed during read")
      }
      append(data, chunk)
    }
    result.push(decode_sdr_record(Bytes::from_array(data)))
    id = next
  }
  guard result.length() == record_count else {
    raise invalid("SDR chain ended before advertised record count")
  }
  result
}

///|
/// Read one local sensor using its SDR identity. For a shared Compact record,
/// pass one of the resolved SdrRecord::sensor_instances() results.
/// Unsupported routing is rejected before sending Get Sensor Reading.
pub async fn Client::read_sensor(
  self : Client,
  sensor : SdrSensor,
) -> SensorReading {
  if sensor.read_support() is Some(reason) {
    raise invalid(reason)
  }
  self.read(GetSensorReading(sensor.number)).sensor_reading()
}

///|
/// Positive/negative going hysteresis in raw counts; zero means none or n/a.
#derive(Eq, @debug.Debug)
pub struct SensorHysteresis {
  positive_raw : Byte
  negative_raw : Byte
}

///|
pub extend SensorHysteresis with Eq::{equal, not_equal}

///|
pub extend SensorHysteresis with @debug.Debug::{to_repr}

///|
/// Report the source rather than treating an unadvertised value as zero.
#derive(Eq, @debug.Debug)
pub(all) enum SensorHysteresisSource {
  NotAdvertised
  Fixed(SensorHysteresis)
  Queried(SensorHysteresis)
}

///|
pub extend SensorHysteresisSource with Eq::{equal, not_equal}

///|
pub extend SensorHysteresisSource with @debug.Debug::{to_repr}

///|
pub fn Response::sensor_hysteresis(
  self : Response,
) -> SensorHysteresis raise ProtocolError {
  let data = command_data(self, "Get Sensor Hysteresis")
  guard data.length() == 2 else {
    raise invalid("Get Sensor Hysteresis payload must contain 2 bytes")
  }
  { positive_raw: data[0], negative_raw: data[1] }
}

///|
/// Read advertised hysteresis for one local, unshared Full/Compact threshold
/// sensor. Fixed values are returned from the record without a sensor request.
pub async fn Client::read_sensor_hysteresis(
  self : Client,
  record : SdrRecord,
) -> SensorHysteresisSource {
  guard record.sensor() is Some(sensor) && sensor.event_type == 1 else {
    raise invalid("hysteresis requires a Full or Compact threshold sensor")
  }
  if sensor.read_support() is Some(reason) {
    raise invalid(reason)
  }
  guard sensor.number != 0xff else { raise invalid("reserved sensor number") }
  match sdr_hysteresis_declaration(record) {
    NoneOrUnspecified => NotAdvertised
    FixedCounts(counts) => Fixed(counts)
    Readable | ReadableSettable => Queried(
      self.exchange(4, 0x25, Bytes::from_array([sensor.number, 0xff])).sensor_hysteresis(),
    )
  }
}

///|
/// Global flags and exactly the per-event mask bytes that were returned.
/// An absent byte is not an explicitly disabled event or a zero mask.
#derive(Eq, @debug.Debug)
pub struct SensorEventEnables {
  messages_enabled : Bool
  scanning_enabled : Bool
  assertion_raw : Bytes
  deassertion_raw : Bytes
}

///|
pub extend SensorEventEnables with Eq::{equal, not_equal}

///|
pub extend SensorEventEnables with @debug.Debug::{to_repr}

///|
fn sensor_event_mask_bytes(data : Bytes) -> (Bytes, Bytes) {
  (
    slice(data, 1, data.length().min(3)),
    if data.length() > 3 { slice(data, 3, data.length()) } else { b"" },
  )
}

///|
pub fn Response::sensor_event_enables(
  self : Response,
) -> SensorEventEnables raise ProtocolError {
  let data = command_data(self, "Get Sensor Event Enable")
  guard data.length() >= 1 && data.length() <= 5 else {
    raise invalid("Get Sensor Event Enable payload must contain 1..5 bytes")
  }
  // IPMI v2.0 rev. 1.1 Table 35-11. Keep optional bytes instead of padding them.
  let (assertion_raw, deassertion_raw) = sensor_event_mask_bytes(data)
  {
    messages_enabled: (data[0] & 0x80) != 0,
    scanning_enabled: (data[0] & 0x40) != 0,
    assertion_raw,
    deassertion_raw,
  }
}

///|
fn local_sensor_for_read(candidate : SdrSensor?, layout_error : String) -> SdrSensor raise ProtocolError {
  guard candidate is Some(sensor) else { raise invalid(layout_error) }
  if sensor.read_support() is Some(reason) {
    raise invalid(reason)
  }
  guard sensor.number != 0xff else { raise invalid("reserved sensor number") }
  sensor
}

///|
/// Query one local unshared Full/Compact sensor without changing state.
pub async fn Client::read_sensor_event_enables(
  self : Client,
  record : SdrRecord,
) -> SensorEventEnables {
  let sensor = local_sensor_for_read(record.sensor(), "event enables require a Full or Compact sensor")
  self.exchange(4, 0x29, Bytes::from_array([sensor.number])).sensor_event_enables()
}

///|
/// Raw masks are retained even when the controller marks state unavailable.
/// Callers must check state_available before interpreting the bytes.
#derive(Eq, @debug.Debug)
pub struct SensorEventStatus {
  messages_enabled : Bool
  scanning_enabled : Bool
  state_available : Bool
  assertion_raw : Bytes
  deassertion_raw : Bytes
}

///|
pub extend SensorEventStatus with Eq::{equal, not_equal}

///|
pub extend SensorEventStatus with @debug.Debug::{to_repr}

///|
pub fn Response::sensor_event_status(
  self : Response,
) -> SensorEventStatus raise ProtocolError {
  let data = command_data(self, "Get Sensor Event Status")
  guard data.length() >= 2 && data.length() <= 5 else {
    raise invalid("Get Sensor Event Status payload must contain 2..5 bytes")
  }
  let (assertion_raw, deassertion_raw) = sensor_event_mask_bytes(data)
  {
    messages_enabled: (data[0] & 0x80) != 0,
    scanning_enabled: (data[0] & 0x40) != 0,
    state_available: (data[0] & 0x20) == 0,
    assertion_raw,
    deassertion_raw,
  }
}

///|
/// Read one local unshared Full/Compact sensor's reported event status.
/// This does not re-arm events or alter latches.
pub async fn Client::read_sensor_event_status(
  self : Client,
  record : SdrRecord,
) -> SensorEventStatus {
  let sensor = local_sensor_for_read(record.sensor(), "event status requires a Full or Compact sensor")
  self.exchange(4, 0x2b, Bytes::from_array([sensor.number])).sensor_event_status()
}

///|
/// Sensor classification returned by the controller, not the SDR declaration.
#derive(Eq, @debug.Debug)
pub struct SensorTypeInfo {
  sensor_type : Byte
  event_type : Byte
  raw_event_type : Byte
}

///|
pub extend SensorTypeInfo with Eq::{equal, not_equal}

///|
pub extend SensorTypeInfo with @debug.Debug::{to_repr}

///|
pub fn Response::sensor_type_info(self : Response) -> SensorTypeInfo raise ProtocolError {
  let data = command_data(self, "Get Sensor Type")
  guard data.length() == 2 else {
    raise invalid("Get Sensor Type payload must contain 2 bytes")
  }
  // Table 35-17: bit 7 is reserved; retain it separately from the event code.
  { sensor_type: data[0], event_type: data[1] & 0x7f, raw_event_type: data[1] }
}

///|
/// Query the actual type codes without changing the SDR interpretation.
pub async fn Client::read_sensor_type(
  self : Client,
  record : SdrRecord,
) -> SensorTypeInfo {
  let sensor = local_sensor_for_read(record.sensor(), "sensor type requires a Full or Compact sensor")
  self.exchange(4, 0x2f, Bytes::from_array([sensor.number])).sensor_type_info()
}

///|
/// Device-reported factors for one requested raw sample. The next-reading byte
/// is table information only; it is not a new measurement or an instruction.
#derive(Eq, @debug.Debug)
pub struct SensorReadingFactors {
  next_reading : Byte
  m : Int32
  b : Int32
  tolerance_half_counts : Int32
  accuracy_base_hundredths_percent : Int32
  accuracy_exponent : Int32
  b_exponent : Int32
  result_exponent : Int32
  raw : Bytes
}

///|
pub extend SensorReadingFactors with Eq::{equal, not_equal}

///|
pub extend SensorReadingFactors with @debug.Debug::{to_repr}

///|
pub fn Response::sensor_reading_factors(
  self : Response,
) -> SensorReadingFactors raise ProtocolError {
  let data = command_data(self, "Get Sensor Reading Factors")
  guard data.length() == 7 else {
    raise invalid("Get Sensor Reading Factors payload must contain 7 bytes")
  }
  let mtol = data[2].to_int()
  let bacc = data[4].to_int()
  let accuracy = data[5].to_int()
  let exps = data[6].to_int()
  {
    next_reading: data[0],
    m: signed_bits(data[1].to_int() | ((mtol & 0xc0) << 2), 10),
    b: signed_bits(data[3].to_int() | ((bacc & 0xc0) << 2), 10),
    tolerance_half_counts: mtol & 63,
    accuracy_base_hundredths_percent: (bacc & 63) | ((accuracy & 0xf0) << 2),
    accuracy_exponent: (accuracy >> 2) & 3,
    b_exponent: signed_bits(exps & 15, 4),
    result_exponent: signed_bits(exps >> 4, 4),
    raw: data,
  }
}

///|
/// Explicitly query one raw byte for a standard local Full analog sensor.
/// This does not measure the sensor, follow the table or change its factors.
pub async fn Client::read_sensor_reading_factors(
  self : Client,
  record : SdrRecord,
  raw : Byte,
) -> SensorReadingFactors {
  let error = "reading factors require a standard Full analog sensor"
  let sensor = local_sensor_for_read(record.sensor(), error)
  guard sensor.record_type == 1 &&
    sensor.analog_format != 3 &&
    sensor.conversion is Some(conversion) &&
    (conversion.linearization <= 11 || conversion.linearization == 0x70) else {
    raise invalid(error)
  }
  self.sensor_reading_factors_response(sensor, raw).sensor_reading_factors()
}

///|
async fn Client::sensor_reading_factors_response(
  self : Client,
  sensor : SdrSensor,
  raw : Byte,
) -> Response {
  self.exchange(4, 0x23, Bytes::from_array([sensor.number, raw]))
}

///|
/// An explicit dynamic reading, keeping the factors that supplied its value.
#derive(Eq, @debug.Debug)
pub struct DynamicSensorSample {
  reading : SensorReading
  value : SensorValue
  factors : SensorReadingFactors?
}

///|
pub extend DynamicSensorSample with Eq::{equal, not_equal}

///|
pub extend DynamicSensorSample with @debug.Debug::{to_repr}

///|
/// Completion-only errors that leave other sensor reads possible.
pub(all) enum DynamicSensorFailure {
  ReadingNotPresent
  FactorsUnavailable(Int32)
}

///|
fn dynamic_sensor_for_read(
  record : SdrRecord,
  error : String,
) -> SdrSensor raise ProtocolError {
  let sensor = local_sensor_for_read(record.sensor(), error)
  guard sensor.record_type == 1 &&
    sensor.event_type == 1 &&
    sensor.analog_format != 3 &&
    sensor.conversion is Some(conversion) &&
    conversion.linearization == 0x70 else {
    raise invalid(error)
  }
  sensor
}

///|
fn value_with_reading_factors(
  sensor : SdrSensor,
  factors : SensorReadingFactors,
  raw : Byte,
) -> Double {
  // IPMI v2.0 rev. 1.1 §36.2: apply the reported factors without L().
  let scale : SensorConversion = {
    linearization: 0,
    m: factors.m,
    b: factors.b,
    b_exponent: factors.b_exponent,
    result_exponent: factors.result_exponent,
  }
  convert_linear_raw(sensor.analog_format, scale, raw.to_int())
}

///|
/// Read a local Full analog threshold sensor whose standard 0x70 conversion
/// needs per-reading factors. Unavailable or disabled readings stop before the
/// factors request. No iteration, OEM factors or state change is performed.
pub async fn Client::read_dynamic_sensor_value(
  self : Client,
  record : SdrRecord,
) -> DynamicSensorSample {
  match self.read_dynamic_sensor_value_result(record) {
    Ok(sample) => sample
    Err(ReadingNotPresent) =>
      raise command_completion_error("Get Sensor Reading", 0xcb)
    Err(FactorsUnavailable(code)) =>
      raise command_completion_error("Get Sensor Reading Factors", code)
  }
}

///|
/// Read one standard dynamic sample for a batch that can retain unreadable
/// sensors. Report a completion-only CBh reading reply or factors failure as a
/// per-sensor result. Other reading failures, malformed replies and exchange
/// errors still raise. Valid unavailable or disabled flags stay in the sample.
pub async fn Client::read_dynamic_sensor_value_result(
  self : Client,
  record : SdrRecord,
) -> Result[DynamicSensorSample, DynamicSensorFailure] {
  let error = "dynamic value requires a standard 0x70 Full analog threshold sensor"
  let sensor = dynamic_sensor_for_read(record, error)
  let reply = self.read(GetSensorReading(sensor.number))
  if reply.completion_code == 0xcb && reply.data.is_empty() {
    return Err(ReadingNotPresent)
  }
  let reading = reply.sensor_reading()
  if !reading.reading_available {
    return Ok({ reading, value: Unavailable, factors: None, })
  }
  if !reading.scanning_enabled {
    return Ok({ reading, value: ScanningDisabled, factors: None, })
  }
  let raw = reading.raw_reading.to_byte()
  let reply = self.sensor_reading_factors_response(sensor, raw)
  if reply.completion_code != 0 && reply.data.is_empty() {
    return Err(FactorsUnavailable(reply.completion_code))
  }
  let factors = reply.sensor_reading_factors()
  let value = value_with_reading_factors(sensor, factors, raw)
  Ok({
    reading,
    value: if value.is_finite() {
      Numeric(value)
    } else {
      Unsupported("dynamic sensor value is out of range")
    },
    factors: Some(factors),
  })
}

///|
pub fn Response::sensor_thresholds(
  self : Response,
) -> SensorThresholds raise ProtocolError {
  let d = command_data(self, "Get Sensor Thresholds")
  guard d.length() == 7 else {
    raise invalid("Get Sensor Thresholds payload must contain 7 bytes")
  }
  {
    readable_mask: d[0].to_int(),
    lower_noncritical: d[1],
    lower_critical: d[2],
    lower_nonrecoverable: d[3],
    upper_noncritical: d[4],
    upper_critical: d[5],
    upper_nonrecoverable: d[6],
  }
}

///|
/// Read threshold settings for a local unshared sensor. No setting command is sent.
pub async fn Client::read_sensor_thresholds(
  self : Client,
  sensor : SdrSensor,
) -> SensorThresholds {
  if sensor.read_support() is Some(reason) {
    raise invalid(reason)
  }
  self.read(GetSensorThresholds(sensor.number)).sensor_thresholds()
}

///|
/// Advertised source for one Full threshold sensor; unsupported is not zero.
#derive(Eq, @debug.Debug)
pub(all) enum SensorThresholdSource {
  NoThresholds
  SdrFixed(SensorThresholds)
  DeviceRead(SensorThresholds)
}

///|
pub extend SensorThresholdSource with Eq::{equal, not_equal}

///|
pub extend SensorThresholdSource with @debug.Debug::{to_repr}

///|
/// Read thresholds from their advertised source. Fixed thresholds come from
/// the SDR, readable ones from one Get Sensor Thresholds command.
pub async fn Client::read_advertised_sensor_thresholds(
  self : Client,
  record : SdrRecord,
) -> SensorThresholdSource {
  let error = "advertised thresholds require a Full threshold sensor"
  let sensor = local_sensor_for_read(record.sensor(), error)
  guard sensor.record_type == 1 && sensor.event_type == 1 else {
    raise invalid(error)
  }
  match (record.data[6].to_int() >> 2) & 3 {
    0 => NoThresholds
    3 => {
      let d = record.data
      SdrFixed({
        readable_mask: d[13].to_int() & 63,
        lower_noncritical: d[36],
        lower_critical: d[35],
        lower_nonrecoverable: d[34],
        upper_noncritical: d[33],
        upper_critical: d[32],
        upper_nonrecoverable: d[31],
      })
    }
    _ => DeviceRead(self.read_sensor_thresholds(sensor))
  }
}

///|
/// A reported threshold and the factors requested for this exact raw byte.
/// It is not a measured reading.
#derive(Eq, @debug.Debug)
pub struct DynamicSensorThreshold {
  raw : Byte
  value : Double
  factors : SensorReadingFactors
}

///|
pub extend DynamicSensorThreshold with Eq::{equal, not_equal}

///|
pub extend DynamicSensorThreshold with @debug.Debug::{to_repr}

///|
/// Converted thresholds from one source. Unreported positions remain None.
#derive(Eq, @debug.Debug)
pub struct DynamicSensorThresholds {
  source : SensorThresholdSource
  lower_noncritical : DynamicSensorThreshold?
  lower_critical : DynamicSensorThreshold?
  lower_nonrecoverable : DynamicSensorThreshold?
  upper_noncritical : DynamicSensorThreshold?
  upper_critical : DynamicSensorThreshold?
  upper_nonrecoverable : DynamicSensorThreshold?
}

///|
pub extend DynamicSensorThresholds with Eq::{equal, not_equal}

///|
pub extend DynamicSensorThresholds with @debug.Debug::{to_repr}

///|
/// Opt in to conversion of the reported thresholds of one local standard
/// 0x70 Full analog threshold sensor. At most one threshold read and six
/// factor reads; equal raw values share a factor response within this call.
/// Never measures the sensor, follows the next-reading byte or writes.
pub async fn Client::read_dynamic_sensor_thresholds(
  self : Client,
  record : SdrRecord,
) -> DynamicSensorThresholds {
  let error = "dynamic thresholds require a standard 0x70 Full analog threshold sensor"
  let sensor = dynamic_sensor_for_read(record, error)
  let source = self.read_advertised_sensor_thresholds(record)
  let samples : Array[DynamicSensorThreshold?] = Array::make(6, None)
  let reported = match source {
    SdrFixed(settings) | DeviceRead(settings) => Some(settings)
    NoThresholds => None
  }
  if reported is Some(settings) {
    let seen : Map[Byte, DynamicSensorThreshold] = Map([])
    for
      index, raw in [
        settings.lower_noncritical,
        settings.lower_critical,
        settings.lower_nonrecoverable,
        settings.upper_noncritical,
        settings.upper_critical,
        settings.upper_nonrecoverable,
      ] {
      if (settings.readable_mask & (1 << index)) != 0 {
        if seen.get(raw) is Some(previous) {
          samples[index] = Some(previous)
        } else {
          let factors = self.read_sensor_reading_factors(record, raw)
          let value = value_with_reading_factors(sensor, factors, raw)
          guard value.is_finite() else {
            raise invalid("dynamic sensor threshold is out of range")
          }
          let converted = { raw, value, factors, }
          seen[raw] = converted
          samples[index] = Some(converted)
        }
      }
    }
  }
  {
    source,
    lower_noncritical: samples[0],
    lower_critical: samples[1],
    lower_nonrecoverable: samples[2],
    upper_noncritical: samples[3],
    upper_critical: samples[4],
    upper_nonrecoverable: samples[5],
  }
}
