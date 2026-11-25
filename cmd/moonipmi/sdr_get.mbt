///|
fn named_sdr_record(
  records : Array[@ipmi.SdrRecord],
  name : String,
) -> @ipmi.SdrRecord? raise {
  let wanted = @utf8.encode(name)
  for record in records {
    let id_offset = match record.record_type {
      1 => 42
      2 => 26
      3 => 11
      0x10 | 0x11 | 0x12 => 10
      _ => continue
    }
    let data = record.data
    guard data.length() > id_offset else {
      raise CliError("truncated SDR identifier")
    }
    let code = data[id_offset].to_int()
    let length = code & 31
    guard length <= 16 && data.length() == id_offset + 1 + length else {
      raise CliError("invalid SDR identifier length")
    }
    if code >> 6 == 3 && data[id_offset + 1:] == wanted[:] {
      return Some(record)
    }
  }
  None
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
  let entity_label = match sensor.entity_id {
    0x0a => " (Power Supply)"
    0x04 => " (Disk or Disk Bay)"
    _ => ""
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
    " Entity ID             : \{entity}\{entity_label}\n",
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
async fn run_sdr_get(client : @ipmi.Client, name : String, csv~ : Bool) -> Unit {
  @async.with_timeout(10000, async fn() {
    let records = client.sdr_records(max_records=64)
    guard named_sdr_record(records, name) is Some(record) else {
      @stdio.stderr.write("Unable to find sensor id '\{name}'\n")
      return
    }
    guard record.record_type == 2 &&
      record.sensor() is Some(sensor) &&
      sensor.name == Some(name) &&
      (
        (sensor.event_type >= 2 && sensor.event_type <= 0x0c) ||
        sensor.event_type == 0x6f
      ) &&
      sensor.sensor_type > 0 &&
      sensor.sensor_type < sensor_type_names.length() else {
      raise CliError(
        "sdr get supports local non-threshold Compact sensors only",
      )
    }
    let reading = client.read_sensor(sensor)
    @stdio.stdout.write(sdr_get_text(record, sensor, reading, csv~))
  })
}
