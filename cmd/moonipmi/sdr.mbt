///|
#borrow(out)
extern "C" fn double_text_ffi(
  value : Double,
  decimals : Int32,
  out : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonipmi_double_text"

///|
priv struct SensorResult {
  sensor : @ipmi.SdrSensor
  reading : @ipmi.SensorReading
}

///|
fn double_text(value : Double, decimals : Int32) -> String raise {
  let out : FixedArray[Byte] = FixedArray::make(64, 0)
  let length = double_text_ffi(value, decimals, out, out.length())
  guard length > 0 && length < out.length() else {
    raise CliError("sensor value could not be formatted")
  }
  @utf8.decode(Bytes::from_array(out[:length]))
}

///|
fn sensor_number(value : Double, always_three : Bool) -> String raise {
  let decimals = if always_three || value.to_int().to_double() != value {
    3
  } else {
    0
  }
  double_text(value, decimals)
}

///|
fn sensor_needs_scientific(sensor : @ipmi.SdrSensor, value : Double) -> Bool {
  let magnitude = value.abs()
  sensor.conversion is Some(factors) &&
  factors.linearization != 0 &&
  (magnitude >= 1.0e15 || (magnitude > 0.0 && magnitude < 0.0005))
}

///|
fn sensor_engineering_number(
  sensor : @ipmi.SdrSensor,
  value : Double,
  always_three : Bool,
) -> String raise {
  if sensor_needs_scientific(sensor, value) {
    double_text(value, -1)
  } else {
    sensor_number(value, always_three)
  }
}

///|
fn sensor_hex(value : Int32, width : Int32) -> String {
  value.to_string(radix=16).pad_start(width, '0')
}

///|
fn sensor_event_labels(
  sensor : @ipmi.SdrSensor,
  status : Bytes,
  preserve_unknown~ : Bool = false,
) -> Array[String] {
  let low = if status.length() >= 1 { status[0].to_int() } else { 0 }
  let high = if status.length() >= 2 { status[1].to_int() & 0x7f } else { 0 }
  let mask = low | (high << 8)
  let names = []
  for offset in 0..<15 {
    if (mask & (1 << offset)) != 0 {
      match sensor.discrete_state_name(offset) {
        Some(name) =>
          names.push(
            if sensor.event_type == 1 && offset % 2 == 0 {
              name + " "
            } else {
              name
            },
          )
        // A partial label on these record families can hide an asserted state.
        None if preserve_unknown ||
          (
            sensor.record_type == 2 &&
            sensor.event_type == 0x6f &&
            (
              sensor.sensor_type == 0x07 ||
              sensor.sensor_type == 0x09 ||
              sensor.sensor_type == 0x0c ||
              sensor.sensor_type == 0x0d ||
              sensor.sensor_type == 0x0f ||
              sensor.sensor_type == 0x10 ||
              sensor.sensor_type == 0x12 ||
              (sensor.sensor_type >= 0x1d && sensor.sensor_type <= 0x23) ||
              sensor.sensor_type == 0x28 ||
              sensor.sensor_type == 0x2b ||
              sensor.sensor_type == 0x2c
            )
          ) => return ["0x" + sensor_hex(mask, 1)]
        None => ()
      }
    }
  }
  if mask != 0 && names.is_empty() {
    ["0x" + sensor_hex(mask, 1)]
  } else {
    names
  }
}

///|
fn sensor_event_text(sensor : @ipmi.SdrSensor, status : Bytes) -> String {
  // Keep unassigned bits visible alongside known states in these Full records.
  let preserve_unknown = sensor.record_type == 1 &&
    sensor.analog_format == 3 &&
    sensor.event_type == 0x6f &&
    (
      sensor.sensor_type == 0x07 ||
      sensor.sensor_type == 0x0d ||
      sensor.sensor_type == 0x25
    )
  sensor_event_labels(sensor, status, preserve_unknown~).join(", ")
}

///|
fn discrete_reading_hex(reading : @ipmi.SensorReading) -> String {
  let data = reading.status_bits
  if data.length() == 0 {
    "na"
  } else {
    "0x" +
    data[0].to_hex() +
    (if data.length() > 1 { data[1].to_hex() } else { "00" })
  }
}

///|
fn uses_dynamic_factors(sensor : @ipmi.SdrSensor) -> Bool {
  sensor.conversion is Some(conversion) &&
  conversion.linearization == 0x70 &&
  sensor.record_type == 1 &&
  sensor.analog_format != 3 &&
  sensor.event_type == 1
}

///|
fn checked_sdr_sensor(
  record : @ipmi.SdrRecord,
  allow_dynamic~ : Bool = false,
) -> @ipmi.SdrSensor raise {
  guard record.sensor() is Some(sensor) else {
    raise CliError("unsupported SDR sensor layout")
  }
  check_sdr_sensor(sensor, allow_dynamic~)
  sensor
}

///|
fn check_sdr_sensor(
  sensor : @ipmi.SdrSensor,
  allow_dynamic~ : Bool = false,
) -> Unit raise {
  if sensor.read_support() is Some(reason) {
    raise CliError(reason)
  }
  if sensor.name is None {
    raise CliError("unsupported sensor ID encoding")
  }
  if sensor.conversion is Some(conversion) &&
    (conversion.linearization < 0 || conversion.linearization > 11) &&
    !(allow_dynamic && uses_dynamic_factors(sensor)) {
    raise CliError("nonlinear/OEM sensor conversion is not implemented")
  }
  if sensor.unit() is None {
    raise CliError("unsupported sensor unit")
  }
}

///|
priv struct ListedSensor {
  record : @ipmi.SdrRecord
  sensor : @ipmi.SdrSensor
  shared : Bool
}

///|
async fn read_sdr_sensor_records(
  client : @ipmi.Client,
  filter~ : SdrFilter = All,
  allow_dynamic~ : Bool = false,
) -> Array[ListedSensor] {
  let records = client.sdr_records(max_records=64)
  let sensors = []
  for record in records {
    if (filter is Full && record.record_type != 1) ||
      (filter is Compact && record.record_type != 2) {
      continue
    }
    if record.record_type != 1 && record.record_type != 2 {
      if filter is Sensors {
        continue
      }
      raise CliError("unsupported SDR record type \{record.record_type}")
    }
    let instances = record.sensor_instances()
    let shared = instances.length() > 1
    for sensor in instances {
      check_sdr_sensor(sensor, allow_dynamic~)
      sensors.push({ record, sensor, shared, })
    }
  }
  sensors
}

///|
fn listed_sensor_reading(
  response : @ipmi.Response,
  shared~ : Bool,
  allow_missing~ : Bool = false,
) -> @ipmi.SensorReading? raise {
  let code = response.completion_code
  if response.data.is_empty() &&
    ((code == 0xcb && (shared || allow_missing)) || (code == 0xcd && shared)) {
    return None
  }
  let reading = response.sensor_reading()
  if shared && reading.reading_available && reading.scanning_enabled &&
    reading.status_bits.is_empty() {
    return None
  }
  Some(reading)
}

///|
fn sdr_status(result : SensorResult, missing~ : String = "ns") -> String {
  if result.sensor.value(result.reading) is Unsupported(_) {
    return "ns"
  }
  sensor_reading_status(result.sensor, result.reading, missing~)
}

///|
fn sensor_reading_status(
  sensor : @ipmi.SdrSensor,
  reading : @ipmi.SensorReading,
  missing~ : String = "ns",
) -> String {
  match sensor.state(reading) {
    Threshold(mask) =>
      @ipmi.SensorState::Threshold(mask).threshold_status().unwrap_or("ok")
    Unavailable | ScanningDisabled => "ns"
    MissingStatus => missing
    Discrete(_) => "ok"
  }
}

///|
fn sdr_display_unit(sensor : @ipmi.SdrSensor) -> String {
  guard sensor.unit() is Some(unit) else { return "unknown" }
  // For a rate, the SDK appends one final /time after the base and modifier.
  // ipmitool prints the base and modifier, including any division between them.
  if sensor.unit_flags >> 3 != 0 && unit.rev_find("/") is Some(index) {
    unit[:index].to_owned()
  } else {
    unit
  }
}

///|
fn sdr_analog_text(
  sensor : @ipmi.SdrSensor,
  value : Double,
  unit : String,
) -> String raise {
  if sensor_needs_scientific(sensor, value) {
    // Truncating a scientific exponent can change the value by many orders.
    return "\{double_text(value, -1)} \{unit}"
  }
  let decimals = if value.to_int().to_double() == value { 0 } else { 2 }
  let text = "\{double_text(value, decimals)} \{unit}"
  // The reference uses a 16-byte buffer for the reading and unit together.
  text[:text.length().min(15)].to_owned()
}

///|
fn sdr_list_text(result : SensorResult) -> String raise {
  let sensor = result.sensor
  let reading = match sensor.value(result.reading) {
    Numeric(value) => sdr_analog_text(sensor, value, sdr_display_unit(sensor))
    Discrete => "0x" + sensor_hex(result.reading.raw_reading, 2)
    _ =>
      if sensor.record_type == 2 {
        "Not Readable"
      } else if result.reading.scanning_enabled {
        "no reading"
      } else {
        "disabled"
      }
  }
  let name = sensor.name.unwrap()
  // Compact sensors can return a valid raw reading with no optional state bytes.
  let status = sdr_status(
    result,
    missing=if sensor.record_type == 2 { "ok" } else { "ns" },
  )
  "\{name.pad_end(16, ' ')} | \{reading.pad_end(17, ' ')} | \{status}\n"
}

///|
fn sdr_threshold_labels(mask : Int32) -> (String, String) {
  for
    (bit, short, full) in [
      (4, "lnr", "Lower Non-Recoverable"),
      (32, "unr", "Upper Non-Recoverable"),
      (2, "lcr", "Lower Critical"),
      (16, "ucr", "Upper Critical"),
      (1, "lnc", "Lower Non-Critical"),
      (8, "unc", "Upper Non-Critical"),
    ] {
    if (mask & bit) != 0 {
      return (short, full)
    }
  }
  ("ok", "ok")
}

///|
fn sdr_extended_status(result : SensorResult) -> String {
  if result.sensor.value(result.reading) is Unsupported(_) {
    return "ns"
  }
  match result.sensor.state(result.reading) {
    Unavailable | ScanningDisabled => "ns"
    Threshold(mask) => sdr_threshold_labels(mask).0
    Discrete(_) | MissingStatus => "ok"
  }
}

///|
fn sdr_extended_text(result : SensorResult) -> String raise {
  let sensor = result.sensor
  let value = if !result.reading.scanning_enabled {
    "Disabled"
  } else {
    match sensor.value(result.reading) {
      Numeric(value) => sdr_analog_text(sensor, value, sdr_display_unit(sensor))
      Discrete => sensor_event_text(sensor, result.reading.status_bits)
      _ => "No Reading"
    }
  }
  sdr_extended_row(sensor, sdr_extended_status(result), value)
}

///|
fn sdr_extended_row(
  sensor : @ipmi.SdrSensor,
  state : String,
  value : String,
) -> String {
  let name = sensor.name.unwrap().pad_end(16, ' ')
  let number = sensor.number.to_hex().to_upper()
  let status = state.pad_end(3, ' ')
  let entity = sensor.entity_id.to_string().pad_start(2, ' ')
  "\{name} | \{number}h | \{status} | \{entity}.\{sensor.entity_instance} | \{value}\n"
}

///|
fn sdr_discrete_csv(result : SensorResult) -> String {
  let sensor = result.sensor
  let events = sensor_event_text(sensor, result.reading.status_bits)
  "\{sensor.name.unwrap()},\{sensor.number.to_hex().to_upper()}h,ok,\{sensor.entity_id}.\{sensor.entity_instance},\{events}\n"
}

///|
fn sdr_unreadable_csv(sensor : @ipmi.SdrSensor) -> String {
  let name = sensor.name.unwrap()
  if sensor.event_type == 1 {
    "\{name},,,ns\n"
  } else {
    "\{name},\{sensor.number.to_hex().to_upper()}h,ns,\{sensor.entity_id}.\{sensor.entity_instance},No Reading\n"
  }
}

///|
fn sdr_metadata_name(
  data : Bytes,
  id_offset : Int32,
  kind : String,
  id_kind : String,
) -> String raise {
  guard data.length() > id_offset else {
    raise CliError("truncated \{kind} SDR")
  }
  let code = data[id_offset].to_int()
  let length = code & 31
  let id = data[id_offset + 1:]
  guard length <= 16 && id.length() == length else {
    raise CliError("invalid \{kind} \{id_kind} ID length")
  }
  guard (code == 0 || code >> 6 == 3) &&
    id.iter().all(b => b >= 0x20 && b <= 0x7e) else {
    raise CliError("unsupported \{id_kind} ID encoding")
  }
  @utf8.decode(id)
}

///|
fn sdr_event_row(data : Bytes, extended~ : Bool, csv~ : Bool) -> String raise {
  let name = sdr_metadata_name(data, 11, "Event-Only", "sensor")
  let number = data[2].to_hex().to_upper()
  let entity = data[3].to_int()
  let instance = data[4].to_int() & 0x7f
  if csv {
    "\{name},\{number}h,ns,\{entity}.\{instance},Event-Only\n"
  } else if extended {
    "\{name.pad_end(16, ' ')} | \{number}h | ns  | \{entity.to_string().pad_start(2, ' ')}.\{instance} | Event-Only\n"
  } else {
    "\{name.pad_end(16, ' ')} | Event-Only        | ns\n"
  }
}

///|
fn sdr_metadata_rows(
  records : Array[@ipmi.SdrRecord],
  filter : SdrMetadataFilter,
  csv~ : Bool,
) -> String raise {
  let rows = []
  for record in records {
    match (filter, record.record_type) {
      (EventOnly(extended~), 3) =>
        rows.push(sdr_event_row(record.data, extended~, csv~))
      (GenericLocators, 0x10) | (FruLocators, 0x11) | (McLocators, 0x12) =>
        rows.push(sdr_locator_row(record, csv~))
      _ => continue
    }
  }
  rows.join("")
}

///|
async fn run_sdr_metadata_list(
  client : @ipmi.Client,
  filter : SdrMetadataFilter,
  csv~ : Bool,
) -> Unit {
  let output = @async.with_timeout(10000, async fn() {
    sdr_metadata_rows(client.sdr_records(max_records=64), filter, csv~)
  })
  @io.Writer::write(@stdio.stdout, output)
}

///|
async fn run_sdr_time_get(client : @ipmi.Client) -> Unit {
  let stamp = client.sdr_clock_time()
  @io.Writer::write(@stdio.stdout,
    "SDR repository clock (raw) : \{stamp}\n" +
    "Timestamp class            : \{ipmi_timestamp_class(stamp)}\n",
  )
}

///|
async fn run_device_sdr_info(
  client : @ipmi.Client,
  scope : @ipmi.DeviceSdrCount,
) -> Unit {
  let info = client.device_sdr_info(scope)
  let count_label = match info.scope {
    LocalLunSensors => "Sensors on LUN 0"
    DeviceRecords => "Device SDR records"
  }
  let luns : Array[String] = []
  for lun in 0..<4 {
    if (info.lun_mask.to_int() & (1 << lun)) != 0 {
      luns.push(lun.to_string())
    }
  }
  let lun_text = if luns.is_empty() { "none reported" } else { luns.join(", ") }
  let population = if info.change_indicator is Some(_) {
    "dynamic"
  } else {
    "static"
  }
  let change_text = match info.change_indicator {
    Some(raw) => "Population change indicator (raw): \{raw}\n"
    None => ""
  }
  @io.Writer::write(@stdio.stdout,
    "\{count_label}: \{info.count.to_int()}\n" +
    "LUNs with sensors: \{lun_text}\n" +
    "Sensor population: \{population}\n" +
    change_text,
  )
}

///|
async fn run_device_sdr_record(client : @ipmi.Client, id : Int32) -> Unit {
  let entry = client.device_sdr_record(id)
  let record = entry.record
  let next = match entry.next_record_id {
    Some(next) => "0x" + sensor_hex(next, 4)
    None => "none"
  }
  let body = record.data.to_array().map(b => b.to_hex()).join("")
  @io.Writer::write(@stdio.stdout,
    "Device SDR record ID: 0x\{sensor_hex(record.record_id, 4)}\n" +
    "Next record ID: \{next}\n" +
    "Record type: 0x\{sensor_hex(record.record_type, 2)}\n" +
    "Record body (hex): \{body}\n",
  )
}

///|
async fn run_sdr_repository_header(client : @ipmi.Client, id : Int32) -> Unit {
  match client.sdr_repository_header(id) {
    None => @io.Writer::write(@stdio.stdout, "SDR repository has no records\n")
    Some(header) => {
      let next = match header.next_record_id {
        Some(next) => "0x" + sensor_hex(next, 4)
        None => "none"
      }
      @io.Writer::write(@stdio.stdout,
        "SDR repository record ID: 0x\{sensor_hex(header.record_id, 4)}\n" +
        "Next record ID: \{next}\n" +
        "Record version: 0x\{header.version.to_hex()}\n" +
        "Record type: 0x\{header.record_type.to_hex()}\n" +
        "Advertised body bytes: \{header.body_bytes.to_int()}\n",
      )
    }
  }
}

///|
async fn run_sdr_list(
  client : @ipmi.Client,
  filter : SdrFilter,
  csv~ : Bool,
  extended~ : Bool = false,
) -> Unit {
  let rows = @async.with_timeout(10000, async fn() {
    let rows = []
    for entry in read_sdr_sensor_records(client, filter~) {
      let response = client.read(@ipmi.GetSensorReading(entry.sensor.number))
      let reading = listed_sensor_reading(response, shared=entry.shared)
      rows.push(sdr_list_row(entry.sensor, reading, csv~, extended~))
    }
    rows
  })
  for row in rows {
    @io.Writer::write(@stdio.stdout, row)
  }
}

///|
fn sdr_list_row(
  sensor : @ipmi.SdrSensor,
  reading : @ipmi.SensorReading?,
  csv~ : Bool,
  extended~ : Bool,
) -> String raise {
  guard reading is Some(reading) else {
    if csv {
      return sdr_unreadable_csv(sensor)
    }
    if extended {
      return sdr_extended_row(sensor, "ns", "No Reading")
    }
    return "\{sensor.name.unwrap().pad_end(16, ' ')} | \{"Not Readable".pad_end(17, ' ')} | ns\n"
  }
  let result : SensorResult = { sensor, reading, }
  if !csv {
    return if extended {
      sdr_extended_text(result)
    } else {
      sdr_list_text(result)
    }
  }
  match sensor.value(reading) {
    Numeric(value) => {
      let status = if extended {
        sdr_extended_status(result)
      } else {
        sdr_status(result)
      }
      "\{sensor.name.unwrap()},\{sensor_engineering_number(sensor, value, false)},\{sdr_display_unit(sensor)},\{status}\n"
    }
    Discrete => sdr_discrete_csv(result)
    Unavailable | ScanningDisabled => sdr_unreadable_csv(sensor)
    Unsupported(_) => "\{sensor.name.unwrap()},,,ns\n"
  }
}

///|
fn sensor_threshold_text(
  sensor : @ipmi.SdrSensor,
  readable : Bool,
  raw : Byte,
) -> String raise {
  if !readable {
    return "na"
  }
  if sensor.analog_format == 3 {
    return "0x" + raw.to_hex()
  }
  guard sensor.engineering_value(raw) is Some(value) else { return "na" }
  sensor_engineering_number(sensor, value, true)
}

///|
fn sensor_thresholds_text(
  sensor : @ipmi.SdrSensor,
  thresholds : @ipmi.SensorThresholds?,
) -> String raise {
  guard thresholds is Some(thresholds) else { return "na,na,na,na,na,na" }
  let mask = thresholds.readable_mask
  [
    sensor_threshold_text(
      sensor,
      (mask & 4) != 0,
      thresholds.lower_nonrecoverable,
    ),
    sensor_threshold_text(sensor, (mask & 2) != 0, thresholds.lower_critical),
    sensor_threshold_text(sensor, (mask & 1) != 0, thresholds.lower_noncritical),
    sensor_threshold_text(sensor, (mask & 8) != 0, thresholds.upper_noncritical),
    sensor_threshold_text(sensor, (mask & 16) != 0, thresholds.upper_critical),
    sensor_threshold_text(
      sensor,
      (mask & 32) != 0,
      thresholds.upper_nonrecoverable,
    ),
  ].join(",")
}

///|
fn sensor_list_row(
  sensor : @ipmi.SdrSensor,
  sample : (@ipmi.SensorReading, @ipmi.SensorValue)?,
  thresholds : @ipmi.SensorThresholds?,
) -> String raise {
  let non_analog_threshold = sensor.event_type == 1 &&
    (sensor.record_type == 2 || sensor.analog_format == 3)
  let compact_discrete = sensor.record_type == 2 && sensor.event_type != 1
  let (reading_text, unit, status) = match sample {
    Some((reading, Numeric(value))) =>
      (
        sensor_engineering_number(sensor, value, true),
        sdr_display_unit(sensor),
        sensor_reading_status(sensor, reading),
      )
    Some((reading, Discrete)) if non_analog_threshold =>
      (
        "0x" + sensor_hex(reading.raw_reading, 1),
        "",
        sensor_reading_status(sensor, reading),
      )
    Some((reading, Discrete)) =>
      (
        "0x" + sensor_hex(reading.raw_reading, 1),
        "discrete",
        discrete_reading_hex(reading),
      )
    None | Some((_, Unavailable | ScanningDisabled)) if compact_discrete =>
      ("na", "discrete", "na")
    Some((_, Unavailable)) if !non_analog_threshold =>
      ("na", sdr_display_unit(sensor), "na")
    _ => ("na", "", "na")
  }
  "\{sensor.name.unwrap()},\{reading_text},\{unit},\{status},\{sensor_thresholds_text(sensor, thresholds)}\n"
}

///|
async fn run_sensor_list(client : @ipmi.Client) -> Unit {
  let rows = @async.with_timeout(10000, async fn() {
    let rows = []
    for entry in read_sdr_sensor_records(client, allow_dynamic=true) {
      let { record, sensor, shared } = entry
      if uses_dynamic_factors(sensor) {
        let sample = match client.read_dynamic_sensor_value_result(record) {
          Ok(sample) => Some((sample.reading, sample.value))
          Err(_) => None
        }
        // The current sample's factors cannot convert a different raw threshold.
        rows.push(sensor_list_row(sensor, sample, None))
        continue
      }
      let response = client.read(@ipmi.GetSensorReading(sensor.number))
      let sample = listed_sensor_reading(response, shared~, allow_missing=true).map(
        reading => (reading, sensor.value(reading)),
      )
      let thresholds = if sensor.record_type == 1 && sensor.event_type == 1 {
        let response = client.read(@ipmi.GetSensorThresholds(sensor.number))
        if response.completion_code != 0 || response.data.is_empty() {
          None
        } else {
          Some(response.sensor_thresholds())
        }
      } else {
        None
      }
      rows.push(sensor_list_row(sensor, sample, thresholds))
    }
    rows
  })
  for row in rows {
    @io.Writer::write(@stdio.stdout, row)
  }
}

///|
// Validate all known name metadata before reading any requested sensor, but
// leave route and conversion checks to the first matched sensor.
fn sensor_reading_index(
  records : Array[@ipmi.SdrRecord],
) -> Map[String, @ipmi.SdrRecord] raise {
  let index = Map([])
  for record in records {
    let name = match record.record_type {
      1 | 2 => {
        guard record.sensor() is Some(sensor) else {
          raise CliError("unsupported SDR sensor layout")
        }
        guard sensor.name is Some(name) else {
          raise CliError("unsupported sensor ID encoding")
        }
        name
      }
      3 => sdr_metadata_name(record.data, 11, "Event-Only", "sensor")
      0x10 | 0x11 | 0x12 =>
        sdr_metadata_name(record.data, 10, "locator", "device")
      _ => continue
    }
    if !index.contains(name) {
      index[name] = record
    }
  }
  index
}

///|
async fn run_sensor_reading(
  client : @ipmi.Client,
  names : Array[String],
  csv~ : Bool,
) -> Int32 {
  if names.is_empty() || names[0] == "help" {
    @io.Writer::write(@stdio.stderr,
      "sensor reading <id> ... [id]\n   id        : name of desired sensor\n",
    )
    return 1
  }
  @async.with_timeout(10000, async fn() {
    let index = sensor_reading_index(client.sdr_records(max_records=64))
    let mut exit_code = 0
    for name in names {
      guard index.get(name) is Some(record) else {
        @io.Writer::write(@stdio.stderr, "Sensor \"\{name}\" not found!\n")
        exit_code = 1
        continue
      }
      if record.record_type != 1 && record.record_type != 2 {
        // A known matching metadata-only record owns the first name.
        continue
      }
      let checked = Ok(checked_sdr_sensor(record, allow_dynamic=true)) catch {
        error => Err(error)
      }
      let sensor = match checked {
        Ok(sensor) => sensor
        Err(CliError(reason)) => {
          @io.Writer::write(@stdio.stderr, "Sensor \"\{name}\": \{reason}\n")
          exit_code = 1
          continue
        }
        Err(error) => raise error
      }
      let value = if uses_dynamic_factors(sensor) {
        let sample = client.read_dynamic_sensor_value(record) catch {
          @ipmi.ProtocolError(reason) => {
            @io.Writer::write(@stdio.stderr, "Sensor \"\{name}\": \{reason}\n")
            return 1
          }
          error => raise error
        }
        sample.value
      } else {
        let response = client.read(@ipmi.GetSensorReading(sensor.number))
        if response.completion_code != 0 || response.data.length() < 2 {
          continue
        }
        let reading = response.sensor_reading()
        if sensor.record_type != 1 {
          continue
        }
        sensor.value(reading)
      }
      match value {
        Numeric(value) => {
          let value = sensor_engineering_number(sensor, value, false)
          if csv {
            @io.Writer::write(@stdio.stdout, "\{name},\{value}\n")
          } else {
            @io.Writer::write(@stdio.stdout, "\{name.pad_end(16, ' ')} | \{value}\n")
          }
        }
        Discrete =>
          @io.Writer::write(@stdio.stderr, "Sensor \"\{name}\" is a discrete sensor!\n")
        Unsupported(reason) => {
          @io.Writer::write(@stdio.stderr, "Sensor \"\{name}\": \{reason}\n")
          exit_code = 1
        }
        Unavailable | ScanningDisabled => ()
      }
    }
    exit_code
  })
}

///|
fn sdr_info_text(info : @ipmi.SdrRepositoryInfo) -> Bytes raise {
  let free_space = match info.free_space {
    0 => "none (full)"
    0xffff => "unspecified"
    0xfffe => "> 64Kb - 2 bytes"
    value => "\{value} bytes"
  }
  let addition = if (info.operations & 4) != 0 {
    boot_timestamp(info.last_addition, context="SDR repository")
  } else {
    b"NA"
  }
  let erase = if (info.operations & 8) != 0 {
    boot_timestamp(info.last_erase, context="SDR repository")
  } else {
    b"NA"
  }
  let update = match (info.operations >> 5) & 3 {
    0 => "unspecified"
    1 => "non-modal"
    2 => "modal"
    _ => "modal and non-modal"
  }
  let yes_no = fn(value : Bool) { if value { "yes" } else { "no" } }
  @utf8.encode(
    "SDR Version                         : 0x\{info.version.to_string(radix=16)}\n" +
    "Record Count                        : \{info.record_count}\n" +
    "Free Space                          : \{free_space}\n" +
    "Most recent Addition                : ",
  ) +
  addition +
  @utf8.encode("\nMost recent Erase                   : ") +
  erase +
  @utf8.encode(
    "\nSDR overflow                        : \{yes_no((info.operations & 128) != 0)}\n" +
    "SDR Repository Update Support       : \{update}\n" +
    "Delete SDR supported                : \{yes_no((info.operations & 8) != 0)}\n" +
    "Partial Add SDR supported           : \{yes_no((info.operations & 4) != 0)}\n" +
    "Reserve SDR repository supported    : \{yes_no((info.operations & 2) != 0)}\n" +
    "SDR Repository Alloc info supported : \{yes_no((info.operations & 1) != 0)}\n",
  )
}

///|
async fn run_sdr_allocation(client : @ipmi.Client) -> Unit {
  let result = @async.with_timeout(10000, async fn() {
    client.sdr_repository_allocation()
  })
  let output = match result {
    None => "SDR repository allocation information not advertised\n"
    Some(info) => {
      let show = fn(v : Int32?) {
        match v {
          Some(n) => n.to_string()
          None => "unspecified"
        }
      }
      "SDR repository allocation\n" +
      "  Possible allocation units : \{show(info.possible_units)}\n" +
      "  Allocation unit bytes     : \{show(info.unit_bytes)}\n" +
      "  Free allocation units     : \{info.free_units}\n" +
      "  Largest free block units  : \{info.largest_free_units}\n" +
      "  Maximum record units      : \{info.max_record_units}\n"
    }
  }
  @io.Writer::write(@stdio.stdout, output)
}
