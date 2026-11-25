///|
fn sdr_capture_name(record : @ipmi.SdrRecord) -> String? {
  try {
    match record.record_type {
      1 | 2 => if record.sensor() is Some(sensor) { sensor.name } else { None }
      3 => Some(sdr_metadata_name(record.data, 11, "Event-Only", "sensor"))
      _ => None
    }
  } catch {
    _ => None
  }
}

///|
fn sdr_capture_bytes(records : Array[@ipmi.SdrRecord], csv : Bool) -> Bytes {
  let output : Array[String] = []
  for i, record in records {
    let id = "0x" + sensor_hex(record.record_id, 4)
    let kind = "0x" + sensor_hex(record.record_type, 2)
    let body = [ for byte in record.data => byte.to_hex() ].join("")
    if csv {
      output.push("\{id},\{kind},\{body}\n")
    } else {
      if i > 0 {
        output.push("\n")
      }
      output.push("SDR Record ID    : \{id}\n")
      output.push("Record Type      : \{kind}\n")
      output.push("Raw Payload      : \{body}\n")
      if sdr_capture_name(record) is Some(name) {
        output.push("Stored Name      : \{name}\n")
      }
      let locator = record.fru_locator() catch { _ => None }
      if locator is Some(locator) {
        if locator.name is Some(name) {
          output.push("Stored Name      : \{name}\n")
        }
        output.push(
          "FRU Entity       : \{locator.entity_id}.\{locator.entity_instance}\n",
        )
        if locator.local_standard_id() is Some(id) {
          output.push("Local FRU ID     : 0x\{id.to_hex()}\n")
        }
      }
    }
  }
  @utf8.encode(output.join(""))
}

///|
async fn run_sdr_readraw(path : String, csv : Bool) -> Unit {
  let capture = read_local_capture(path, 1064960L, "SDR capture")
  let records = @ipmi.decode_sdr_capture(capture)
  if records.is_empty() {
    @stdio.stderr.write("SDR capture is empty\n")
    return
  }
  @stdio.stdout.write(sdr_capture_bytes(records, csv))
}
