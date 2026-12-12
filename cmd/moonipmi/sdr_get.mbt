///|
// A packed ID counts characters, so validate its storage before applying
// any single-byte length checks. Only printable ASCII is a lookup key.
fn sdr_lookup_name(record : @ipmi.SdrRecord) -> String? raise {
  if record.stored_packed_ascii_name() is Some(_) ||
    record.stored_bcd_plus_name() is Some(_) {
    return None
  }
  let data = record.data
  let (code, id) = match record.record_type {
    1 | 2 => {
      guard record.sensor() is Some(sensor) else {
        raise CliError("unsupported SDR sensor layout")
      }
      if sensor.name is Some(name) && !name.is_empty() {
        return Some(name)
      }
      // The SDK strips validated zero padding from fixed-length fields.
      let at = if record.record_type == 1 { 42 } else { 26 }
      (data[at], sensor.raw_name[:])
    }
    3 => sdr_metadata_id(data, 11, "Event-Only", "sensor")
    0x10 | 0x11 | 0x12 => sdr_metadata_id(data, 10, "locator", "device")
    _ => return None
  }
  if (code == 0 || code == 0xc0) && id.is_empty() {
    return None
  }
  if id.iter().any(b => b >= 0x80) &&
    @ipmi.decode_sdr_latin1_name(code, id.to_owned()) is Some(_) {
    return None
  }
  let kind = if record.record_type <= 3 { "sensor" } else { "device" }
  Some(sdr_ascii_id(code, id, kind))
}

///|
fn named_sdr_record(
  records : Array[@ipmi.SdrRecord],
  name : String,
) -> @ipmi.SdrRecord? raise {
  for record in records {
    if sdr_lookup_name(record) == Some(name) {
      return Some(record)
    }
  }
  None
}

///|
fn named_sdr_get(
  records : Array[@ipmi.SdrRecord],
  name : String,
) -> (@ipmi.SdrRecord, @ipmi.SdrSensor?)? raise {
  let ordinary = []
  let members = []
  for record in records {
    let sharing = record.stored_compact_sharing() catch { _ => None }
    guard sharing is Some(sharing) && sharing.share_count > 1 else {
      ordinary.push(record)
      continue
    }
    let instances = record.sensor_instances() catch {
      _ => continue
    }
    for sensor in instances {
      if sensor.name == Some(name) {
        members.push((record, sensor))
      }
    }
  }
  // Preserve first-match order among ordinary names. A resolved member needs
  // a unique declaration, since its name was derived from another identifier.
  if members.is_empty() {
    return named_sdr_record(ordinary, name).map(record => (record, None))
  }
  let (record, sensor) = members[0]
  let other = if members.length() > 1 {
    Some(members[1].0)
  } else {
    named_sdr_record(ordinary, name)
  }
  if other is Some(other) {
    raise CliError(
      "Ambiguous SDR name '\{name}' in records 0x\{sensor_hex(record.record_id, 4)} and 0x\{sensor_hex(other.record_id, 4)}",
    )
  }
  Some((record, Some(sensor)))
}

///|
fn sdr_get_entity_label(id : Int32) -> String {
  match id {
    0x0a => "Power Supply"
    0x04 => "Disk or Disk Bay"
    _ => ""
  }
}

///|
fn sdr_get_text(
  record : @ipmi.SdrRecord,
  sensor : @ipmi.SdrSensor,
  reading : @ipmi.SensorReading,
  csv~ : Bool,
) -> String raise {
  let name = sensor.name.unwrap()
  let number = sensor.number.to_int()
  let entity = "\{sensor.entity_id}.\{sensor.entity_instance}"
  let state = sensor.state(reading)
  let has_states = state is Discrete(_)
  let labels = if has_states {
    sensor_event_labels(sensor, reading.status_bits, preserve_unknown=true)
  } else {
    []
  }
  if csv {
    let status = if has_states { "ok" } else { "ns" }
    let detail = if has_states { labels.join(", ") } else { "No Reading" }
    return "\{name},\{sensor.number.to_hex().to_upper()}h,\{status},\{entity},\{detail}\n"
  }
  let entity_label = sdr_get_entity_label(sensor.entity_id)
  let entity_text = if entity_label == "" {
    entity
  } else {
    "\{entity} (\{entity_label})"
  }
  let value = if !reading.scanning_enabled {
    "Disabled"
  } else if !reading.reading_available {
    "No Reading"
  } else {
    sensor_hex(reading.raw_reading, 1) + "h"
  }
  let kind = sel_sensor_type(sensor.sensor_type)
  let modes = [
    "Per-threshold", "Entire Sensor Only", "Global Disable Only", "No Events From Sensor",
  ]
  let lines = [
    "Sensor ID              : \{name} (0x\{sensor_hex(number, 1)})\n",
    " Entity ID             : \{entity_text}\n",
    " Sensor Type (Discrete): \{kind} (0x\{sensor_hex(sensor.sensor_type, 2)})\n",
    " Sensor Reading        : \{value}\n",
    " Event Message Control : \{modes[record.data[6].to_int() & 3]}\n",
  ]
  if state is MissingStatus {
    lines.push(" States Asserted       : No status bytes\n")
  } else if !labels.is_empty() {
    lines.push(" States Asserted       : \{kind}\n")
    for label in labels {
      lines.push("                         [\{label}]\n")
    }
  }
  lines.push(
    " OEM                   : \{record.data[25].to_int().to_string(radix=16).to_upper()}\n\n",
  )
  lines.join("")
}

///|
fn full_sdr_get_text(
  record : @ipmi.SdrRecord,
  sensor : @ipmi.SdrSensor,
  reading : @ipmi.SensorReading,
  csv~ : Bool,
) -> String raise {
  let name = sensor.name.unwrap()
  let entity = "\{sensor.entity_id}.\{sensor.entity_instance}"
  let label = sdr_get_entity_label(sensor.entity_id)
  let kind = sel_sensor_type(sensor.sensor_type)
  let unit = sdr_display_unit(sensor)
  let value = match sensor.value(reading) {
    Numeric(value) => Some(sensor_engineering_number(sensor, value, false))
    _ => None
  }
  let status = match (value, sensor.state(reading)) {
    (Some(_), Threshold(mask)) => Some(sdr_threshold_labels(mask).1)
    _ => None
  }
  let data = record.data
  if csv {
    let fields = [
      name,
      value.unwrap_or(""),
      if value is Some(_) {
        unit
      } else {
        ""
      },
      status.unwrap_or("ns"),
      entity,
      label,
      kind,
    ]
    // Full SDR body offsets. The three normal readings and six thresholds
    // have independent presence masks; the two range endpoints are mandatory.
    let specified = data[25].to_int()
    let readable = data[13].to_int()
    for
      (offset, present) in [
        (26, specified & 1),
        (28, specified & 4),
        (27, specified & 2),
        (31, readable & 32),
        (32, readable & 16),
        (33, readable & 8),
        (34, readable & 4),
        (35, readable & 2),
        (36, readable & 1),
        (30, 1),
        (29, 1),
      ] {
      fields.push(
        if present == 0 {
          ""
        } else {
          sensor_threshold_text(sensor, true, data[offset])
        },
      )
    }
    return fields.join(",") + "\n"
  }
  let display = if !reading.scanning_enabled {
    "Disabled"
  } else if value is Some(number) {
    let factors = sensor.conversion.unwrap()
    if factors.linearization == 0 {
      // The six tolerance bits encode half raw units; the additive offset is irrelevant.
      let raw_tolerance = data[20].to_int() & 63
      let tolerance = (factors.m.abs() * raw_tolerance).to_double() /
        2.0 *
        @math.pow(10.0, factors.result_exponent.to_double())
      "\{number} (+/- \{sensor_number(tolerance, false)}) \{unit}"
    } else {
      "\{number} \{unit} (fixed-conversion tolerance not shown)"
    }
  } else {
    "No Reading"
  }
  let entity_text = if label == "" { entity } else { "\{entity} (\{label})" }
  let status_text = status.unwrap_or("Not Available")
  [
    "Sensor ID              : \{name} (0x\{sensor_hex(sensor.number.to_int(), 1)})\n",
    " Entity ID             : \{entity_text}\n",
    " Sensor Type (Threshold)  : \{kind} (0x\{sensor_hex(sensor.sensor_type, 2)})\n",
    " Sensor Reading        : \{display}\n",
    " Status                : \{status_text}\n\n",
  ].join("")
}

///|
fn sdr_get_event_only_text(
  sensor : @ipmi.SdrEventOnlySensor,
  name : String,
) -> String raise {
  let id = sensor.entity_id.to_int()
  let instance = sensor.entity_instance.to_int() & 0x7f
  let entity = "\{id}.\{instance}"
  let label = sdr_get_entity_label(id)
  let entity_text = if label == "" { entity } else { "\{entity} (\{label})" }
  let code = sensor.sensor_type.to_int()
  let kind = sel_sensor_type(code)
  [
    "Sensor ID              : \{name} (0x\{sensor_hex(sensor.number.to_int(), 1)})\n",
    "Entity ID              : \{entity_text}\n",
    "Sensor Type            : \{kind} (0x\{sensor_hex(code, 2)})\n\n",
  ].join("")
}

///|
fn sdr_get_fru_locator_text(
  locator : @ipmi.SdrFruLocator,
  name : String,
  id : Byte,
) -> String {
  let entity = "\{locator.entity_id}.\{locator.entity_instance}"
  let label = sdr_get_entity_label(locator.entity_id)
  let entity_text = if label == "" { entity } else { "\{entity} (\{label})" }
  let hex = fn(value : Int32) { sensor_hex(value, 1).to_upper() + "h" }
  [
    "Device ID              : \{name}\n",
    "Entity ID              : \{entity_text}\n",
    "Device Access Address  : \{locator.access_address.to_hex().to_upper()}h\n",
    "Logical FRU Device     : \{id.to_hex().to_upper()}h\n",
    "Channel Number         : \{hex(locator.channel())}\n",
    "LUN.Bus                : \{hex(locator.access_lun)}.\{hex(locator.private_bus)}\n",
    "Device Type.Modifier   : \{hex(locator.device_type.to_int())}.\{hex(locator.device_modifier.to_int())} (IPMI FRU Inventory)\n",
    "OEM                    : \{locator.oem.to_hex().to_upper()}h\n\n",
  ].join("")
}

///|
async fn run_sdr_get(client : @ipmi.Client, name : String, csv~ : Bool) -> Unit {
  @async.with_timeout(10000, async fn() {
    let records = client.sdr_records()
    guard named_sdr_get(records, name) is Some((record, resolved)) else {
      @io.Writer::write(@stdio.stderr, "Unable to find sensor id '\{name}'\n")
      return
    }
    if record.record_type == 3 {
      guard record.event_only_sensor() is Some(sensor) &&
        sensor.name == Some(name) else {
        raise CliError("sdr get requires a printable Event-Only sensor name")
      }
      @io.Writer::write(@stdio.stdout, sdr_get_event_only_text(sensor, name))
      return
    }
    if record.record_type == 0x11 {
      guard record.fru_locator() is Some(locator) &&
        locator.name is Some(stored_name) &&
        locator.local_standard_id() is Some(id) else {
        raise CliError(
          "sdr get requires a printable standard local logical FRU locator",
        )
      }
      @io.Writer::write(
        @stdio.stdout,
        sdr_get_fru_locator_text(locator, stored_name, id),
      )
      return
    }
    if record.record_type == 1 {
      let sensor = checked_sdr_sensor(record)
      guard sensor.event_type == 1 &&
        sensor.analog_format != 3 &&
        sensor.sensor_type > 0 &&
        sensor.sensor_type < sensor_type_names.length() else {
        raise CliError(
          "sdr get requires a standard Full analog threshold sensor",
        )
      }
      let reading = client.read_sensor(sensor)
      @io.Writer::write(@stdio.stdout, full_sdr_get_text(record, sensor, reading, csv~))
      return
    }
    let selected = if resolved is Some(_) { resolved } else { record.sensor() }
    guard record.record_type == 2 &&
      selected is Some(sensor) &&
      sensor.name == Some(name) &&
      (
        (sensor.event_type >= 2 && sensor.event_type <= 0x0c) ||
        sensor.event_type == 0x6f
      ) &&
      sensor.sensor_type > 0 &&
      sensor.sensor_type < sensor_type_names.length() else {
      raise CliError(
        "sdr get requires a local Full analog threshold sensor, a local Compact discrete sensor, an Event-Only record, or a standard local logical FRU locator",
      )
    }
    let reading = client.read_sensor(sensor)
    @io.Writer::write(@stdio.stdout, sdr_get_text(record, sensor, reading, csv~))
  })
}

///|
async fn named_sdr_read_record(
  client : @ipmi.Client,
  name : String,
) -> @ipmi.SdrRecord {
  let records = client.sdr_records()
  guard named_sdr_record(records, name) is Some(record) else {
    raise CliError("Unable to find sensor id '\{name}'")
  }
  record
}

///|
async fn run_sdr_hysteresis(client : @ipmi.Client, name : String) -> Unit {
  let result = @async.with_timeout(10000, async fn() {
    client.read_sensor_hysteresis(named_sdr_read_record(client, name))
  })
  let output = match result {
    NotAdvertised => "Sensor \{name}: hysteresis not advertised\n"
    Fixed(counts) | Queried(counts) => {
      let source = if result is Fixed(_) { "fixed SDR" } else { "sensor read" }
      "Sensor \{name}: hysteresis (raw counts from \{source})\n" +
      "  Positive-going : 0x\{counts.positive_raw.to_hex()}\n" +
      "  Negative-going : 0x\{counts.negative_raw.to_hex()}\n"
    }
  }
  @io.Writer::write(@stdio.stdout, output)
}

///|
fn sdr_optional_mask_bytes(raw : Bytes) -> String {
  if raw.is_empty() {
    "not reported"
  } else {
    [ for value in raw => "0x" + value.to_hex() ].join(" ")
  }
}

///|
async fn run_sdr_event_enables(client : @ipmi.Client, name : String) -> Unit {
  let result = @async.with_timeout(10000, async fn() {
    client.read_sensor_event_enables(named_sdr_read_record(client, name))
  })
  let messages = if result.messages_enabled { "enabled" } else { "disabled" }
  let scanning = if result.scanning_enabled { "enabled" } else { "disabled" }
  let assertion = sdr_optional_mask_bytes(result.assertion_raw)
  let deassertion = sdr_optional_mask_bytes(result.deassertion_raw)
  @io.Writer::write(@stdio.stdout,
    "Sensor \{name}: event enables\n" +
    "  Event messages    : \{messages}\n" +
    "  Sensor scanning   : \{scanning}\n" +
    "  Assertion bytes   : \{assertion}\n" +
    "  Deassertion bytes : \{deassertion}\n",
  )
}

///|
async fn run_sdr_event_status(client : @ipmi.Client, name : String) -> Unit {
  let (result, auto_rearm) = @async.with_timeout(10000, async fn() {
    let record = named_sdr_read_record(client, name)
    let status = client.read_sensor_event_status(record)
    (status, (record.data[6] & 0x40) != 0)
  })
  let messages = if result.messages_enabled { "enabled" } else { "disabled" }
  let scanning = if result.scanning_enabled { "enabled" } else { "disabled" }
  let mode = if auto_rearm {
    "present (automatic re-arm)"
  } else {
    "latched (manual re-arm)"
  }
  let state = if result.state_available { "available" } else { "unavailable" }
  let render = fn(raw) {
    if result.state_available {
      sdr_optional_mask_bytes(raw)
    } else {
      "not interpreted (state unavailable)"
    }
  }
  @io.Writer::write(@stdio.stdout,
    "Sensor \{name}: event status\n" +
    "  Event messages    : \{messages}\n" +
    "  Sensor scanning   : \{scanning}\n" +
    "  Status mode       : \{mode}\n" +
    "  State             : \{state}\n" +
    "  Assertion bytes   : \{render(result.assertion_raw)}\n" +
    "  Deassertion bytes : \{render(result.deassertion_raw)}\n",
  )
}

///|
async fn run_sdr_reported_type(client : @ipmi.Client, name : String) -> Unit {
  let (declared, actual) = @async.with_timeout(10000, async fn() {
    let record = named_sdr_read_record(client, name)
    let actual = client.read_sensor_type(record)
    // The read above validates that the matching record is Full or Compact.
    (record.sensor().unwrap(), actual)
  })
  let same = actual.sensor_type.to_int() == declared.sensor_type &&
    actual.event_type.to_int() == declared.event_type
  @io.Writer::write(@stdio.stdout,
    "Sensor \{name}: reported type\n" +
    "  Sensor type      : 0x\{actual.sensor_type.to_hex()}\n" +
    "  Event type       : 0x\{actual.event_type.to_hex()}\n" +
    "  Raw event byte   : 0x\{actual.raw_event_type.to_hex()}\n" +
    "  SDR sensor/event : 0x\{sensor_hex(declared.sensor_type, 2)}/0x\{sensor_hex(declared.event_type, 2)}\n" +
    "  Matches SDR      : \{if same { "yes" } else { "no" }}\n",
  )
}

///|
async fn run_sdr_factors(
  client : @ipmi.Client,
  name : String,
  sample : Byte,
) -> Unit {
  let factors = @async.with_timeout(10000, async fn() {
    client.read_sensor_reading_factors(
      named_sdr_read_record(client, name),
      sample,
    )
  })
  let raw = [ for value in factors.raw => value.to_hex() ].join("")
  @io.Writer::write(@stdio.stdout,
    "Sensor \{name}: reading factors for 0x\{sample.to_hex()}\n" +
    "  Next reading        : 0x\{factors.next_reading.to_hex()}\n" +
    "  M / B               : \{factors.m} / \{factors.b}\n" +
    "  B / result exponent : \{factors.b_exponent} / \{factors.result_exponent}\n" +
    "  Tolerance half-counts : \{factors.tolerance_half_counts}\n" +
    "  Accuracy base / exponent : \{factors.accuracy_base_hundredths_percent} / \{factors.accuracy_exponent}\n" +
    "  Raw payload         : \{raw}\n",
  )
}

///|
async fn run_sdr_dynamic_value(client : @ipmi.Client, name : String) -> Unit {
  let (sample, unit) = @async.with_timeout(10000, async fn() {
    let record = named_sdr_read_record(client, name)
    let sample = client.read_dynamic_sensor_value(record)
    (sample, record.sensor().unwrap().unit())
  })
  let details = match sample.value {
    Numeric(value) => {
      let raw = sensor_hex(sample.reading.raw_reading, 2)
      let unit = unit.unwrap_or("(unit not reported)")
      "  Raw reading : 0x\{raw}\n" +
      "  Value       : \{sensor_engineering_number_for_dynamic(value)} \{unit}\n"
    }
    Unavailable => "  Unavailable (no factors requested)\n"
    ScanningDisabled => "  Scanning disabled (no factors requested)\n"
    Unsupported(reason) => raise CliError(reason)
    Discrete => raise CliError("expected a dynamic analog value")
  }
  @io.Writer::write(@stdio.stdout, "Sensor \{name}: dynamic value\n" + details)
}

///|
async fn run_sdr_dynamic_thresholds(
  client : @ipmi.Client,
  name : String,
) -> Unit {
  let (thresholds, unit) = @async.with_timeout(10000, async fn() {
    let record = named_sdr_read_record(client, name)
    let thresholds = client.read_dynamic_sensor_thresholds(record)
    (
      thresholds,
      record.sensor().unwrap().unit().unwrap_or("(unit not reported)"),
    )
  })
  let source = match thresholds.source {
    NoThresholds => {
      @io.Writer::write(@stdio.stdout, "Sensor \{name}: dynamic thresholds not advertised\n")
      return
    }
    SdrFixed(_) => "fixed SDR"
    DeviceRead(_) => "sensor read"
  }
  let fields = ["Sensor \{name}: dynamic thresholds (raw bytes from \{source})"]
  for
    (label, threshold) in [
      ("Lower noncritical", thresholds.lower_noncritical),
      ("Lower critical", thresholds.lower_critical),
      ("Lower nonrecoverable", thresholds.lower_nonrecoverable),
      ("Upper noncritical", thresholds.upper_noncritical),
      ("Upper critical", thresholds.upper_critical),
      ("Upper nonrecoverable", thresholds.upper_nonrecoverable),
    ] {
    let text = match threshold {
      Some(sample) => {
        let value = sensor_engineering_number_for_dynamic(sample.value)
        "\{value} \{unit} (raw 0x\{sample.raw.to_hex()})"
      }
      None => "not reported"
    }
    fields.push("  \{label.pad_end(21, ' ')}: \{text}")
  }
  @io.Writer::write(@stdio.stdout, fields.join("\n") + "\n")
}

///|
fn sensor_engineering_number_for_dynamic(value : Double) -> String raise {
  let magnitude = value.abs()
  if magnitude >= 1.0e15 || (magnitude > 0.0 && magnitude < 0.0005) {
    double_text(value, -1)
  } else {
    sensor_number(value, false)
  }
}

///|
fn sdr_thresholds_raw_text(
  name : String,
  result : @ipmi.SensorThresholdSource,
) -> String {
  match result {
    NoThresholds => "Sensor \{name}: thresholds not advertised\n"
    SdrFixed(value) | DeviceRead(value) => {
      let source = if result is SdrFixed(_) {
        "fixed SDR"
      } else {
        "sensor read"
      }
      let fields = ["Sensor \{name}: thresholds (raw bytes from \{source})"]
      for
        (index, label, raw) in [
          (0, "Lower noncritical", value.lower_noncritical),
          (1, "Lower critical", value.lower_critical),
          (2, "Lower nonrecoverable", value.lower_nonrecoverable),
          (3, "Upper noncritical", value.upper_noncritical),
          (4, "Upper critical", value.upper_critical),
          (5, "Upper nonrecoverable", value.upper_nonrecoverable),
        ] {
        let text = if (value.readable_mask & (1 << index)) != 0 {
          "0x" + raw.to_hex()
        } else {
          "not reported"
        }
        fields.push("  \{label.pad_end(21, ' ')}: \{text}")
      }
      fields.join("\n") + "\n"
    }
  }
}

///|
async fn run_sdr_thresholds(client : @ipmi.Client, name : String) -> Unit {
  let result = @async.with_timeout(10000, async fn() {
    client.read_advertised_sensor_thresholds(
      named_sdr_read_record(client, name),
    )
  })
  @io.Writer::write(@stdio.stdout, sdr_thresholds_raw_text(name, result))
}

///|
fn sensor_get_presence_text(
  sensor : @ipmi.SdrSensor,
  reading : @ipmi.SensorReading,
) -> String {
  guard sensor.entity_presence(reading) is Some(state) else { return "" }
  "Entity Presence: \{entity_presence_text(state)}\n"
}

///|
fn entity_presence_text(state : @ipmi.EntityPresence) -> String {
  match state {
    Present => "Present"
    Absent => "Absent"
    EntityDisabled => "Entity disabled (reported present)"
    ReadingUnavailable => "Unknown (reading unavailable)"
    ScanningDisabled => "Unknown (scanning disabled)"
    NoStatus => "Unknown (no status bytes)"
    NoAssertedState => "Unknown (no asserted state)"
    ConflictingStates(mask) =>
      "Unknown (conflicting states 0x\{sensor_hex(mask, 1)})"
    UnrecognizedMask(mask) =>
      "Unknown (unrecognized mask 0x\{sensor_hex(mask, 1)})"
  }
}

///|
async fn run_sensor_get(client : @ipmi.Client, name : String) -> Unit {
  let output = @async.with_timeout(10000, async fn() {
    let record = named_sdr_read_record(client, name)
    let scope = "sensor get requires a local Full analog threshold or Compact discrete sensor"
    if record.record_type == 2 {
      guard record.sensor() is Some(sensor) &&
        sensor.name == Some(name) &&
        (
          (sensor.event_type >= 2 && sensor.event_type <= 0x0c) ||
          sensor.event_type == 0x6f
        ) &&
        sensor.sensor_type > 0 &&
        sensor.sensor_type < sensor_type_names.length() else {
        raise CliError(scope)
      }
      guard sensor.number != 0xff else {
        raise CliError("reserved sensor number")
      }
      let reading = client.read_sensor(sensor)
      return sdr_get_text(record, sensor, reading, csv=false) +
        sensor_get_presence_text(sensor, reading)
    }
    guard record.record_type == 1 else { raise CliError(scope) }
    let sensor = checked_sdr_sensor(record)
    guard sensor.event_type == 1 &&
      sensor.analog_format != 3 &&
      sensor.sensor_type > 0 &&
      sensor.sensor_type < sensor_type_names.length() else {
      raise CliError(scope)
    }
    guard sensor.number != 0xff else {
      raise CliError("reserved sensor number")
    }
    let reading = client.read_sensor(sensor)
    let thresholds = client.read_advertised_sensor_thresholds(record)
    full_sdr_get_text(record, sensor, reading, csv=false) +
    sdr_thresholds_raw_text(name, thresholds)
  })
  @io.Writer::write(@stdio.stdout, output)
}
