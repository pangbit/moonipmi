///|
fn sdr_locator_row(record : @ipmi.SdrRecord, csv~ : Bool) -> String raise {
  let data = record.data
  // All three standard locator layouts share the entity, OEM and ID offsets.
  let name = sdr_metadata_name(data, 10, "locator", "device")
  let entity = data[7].to_int()
  let instance = data[8].to_int() & 0x7f
  let status = if record.record_type == 0x12 { "ok" } else { "ns" }
  if csv {
    return "\{name},00h,\{status},\{entity}.\{instance}\n"
  }
  let detail = match record.record_type {
    0x10 =>
      "Generic Device @\{data[0].to_hex().to_upper()}h:\{data[1].to_hex().to_upper()}h.\{data[9].to_int()}"
    0x11 => {
      let kind = if (data[2] & 0x80) != 0 { "Logical" } else { "Physical" }
      "\{kind} FRU @\{data[1].to_hex().to_upper()}h"
    }
    0x12 => {
      let kind = if (data[2] & 0x20) != 0 { "Static" } else { "Dynamic" }
      "\{kind} MC @ \{data[0].to_hex().to_upper()}h"
    }
    _ => raise CliError("expected a standard device locator")
  }
  "\{name.pad_end(16, ' ')} | 00h | \{status}  | \{entity.to_string().pad_start(2, ' ')}.\{instance} | \{detail}\n"
}

///|
priv struct SdrEntitySelector {
  id : Int32
  instance : Int32
}

///|
fn sdr_entity_selector(text : String) -> SdrEntitySelector raise {
  let decimal = fn(digits : StringView, maximum : Int32) -> Int32 raise {
    guard !digits.is_empty() && digits.all(c => c >= '0' && c <= '9') else {
      raise CliError("expected a decimal SDR entity ID or ID.instance")
    }
    let value = @string.parse_int(digits, radix=10) catch {
      _ => raise CliError("SDR entity selector out of range")
    }
    guard value <= maximum else {
      raise CliError("SDR entity selector out of range")
    }
    value
  }
  // Instance 127 selects every instance, as when the instance is omitted.
  match text.split_once(".") {
    Some((id, instance)) =>
      { id: decimal(id, 255), instance: decimal(instance, 127), }
    None => { id: decimal(text[:], 255), instance: 127, }
  }
}

///|
fn SdrEntitySelector::matches(
  self : SdrEntitySelector,
  record : @ipmi.SdrRecord,
) -> Bool raise {
  let offset = match record.record_type {
    1 | 2 | 3 => 3
    0x10 | 0x11 | 0x12 => 7
    _ => return false
  }
  let data = record.data
  guard data.length() > offset + 1 else {
    raise CliError("truncated SDR entity")
  }
  // Compact records are filtered by instance after their members are resolved.
  data[offset].to_int() == self.id &&
  (record.record_type == 2 ||
    self.instance == 127 ||
    (data[offset + 1].to_int() & 0x7f) == self.instance)
}

///|
async fn sdr_inventory_rows(
  records : Array[@ipmi.SdrRecord],
  type_id : Int32?,
  read_sensor : async (@ipmi.SdrSensor) -> @ipmi.Response,
  csv~ : Bool,
  entity~ : SdrEntitySelector? = None,
) -> String {
  let rows = []
  for record in records {
    if type_id is Some(_) && record.sensor_type() != type_id {
      continue
    }
    if entity is Some(selector) && !selector.matches(record) {
      continue
    }
    match record.record_type {
      1 | 2 => {
        let instances = record.sensor_instances()
        let shared = instances.length() > 1
        for sensor in instances {
          if entity is Some(selector) &&
            selector.instance != 127 &&
            sensor.entity_instance != selector.instance {
            continue
          }
          check_sdr_sensor(sensor)
          let reading = listed_sensor_reading(
            read_sensor(sensor),
            shared~,
            allow_missing=true,
          )
          rows.push(sdr_list_row(sensor, reading, csv~, extended=true))
        }
      }
      3 => rows.push(sdr_event_row(record.data, csv~, extended=true))
      0x10 | 0x11 | 0x12 => rows.push(sdr_locator_row(record, csv~))
      _ => continue
    }
  }
  rows.join("")
}

///|
async fn run_sdr_inventory(
  client : @ipmi.Client,
  type_id : Int32?,
  csv~ : Bool,
  entity~ : SdrEntitySelector? = None,
) -> Unit {
  let rows = @async.with_timeout(10000, async fn() {
    sdr_inventory_rows(
      client.sdr_records(max_records=64),
      type_id,
      async fn(sensor) { client.read(@ipmi.GetSensorReading(sensor.number)) },
      csv~,
      entity~,
    )
  })
  @io.Writer::write(@stdio.stdout, rows)
}
