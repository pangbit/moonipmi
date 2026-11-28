///|
async fn run_saved_sensor_reading(
  sdr : String,
  request : String,
  reply : String,
  factor_paths~ : (String, String)? = None,
) -> Unit {
  let result = @ipmi.decode_saved_sensor_reading(
    read_local_capture(sdr, 260L, "saved sensor SDR"),
    read_local_capture(request, 3L, "saved Get Sensor Reading request"),
    read_local_capture(reply, 7L, "saved Get Sensor Reading reply"),
  )
  let reading = result.reading
  let available = if reading.reading_available { "yes" } else { "no" }
  let scanning = if reading.scanning_enabled { "enabled" } else { "disabled" }
  let events = if reading.events_enabled { "enabled" } else { "disabled" }
  let raw = [ for byte_ in result.response_data => byte_.to_hex() ].join("")
  let resolved = match factor_paths {
    None => None
    Some((request, reply)) =>
      Some(
        result.with_saved_factors(
          read_local_capture(request, 4L, "saved reading factors request"),
          read_local_capture(reply, 10L, "saved reading factors reply"),
        ),
      )
  }
  let value : @ipmi.SensorValue = if resolved is Some(sample) {
    Numeric(sample.value)
  } else {
    result.interpreted_value()
  }
  let observed = match value {
    Numeric(value) => {
      let unit = result.sensor.unit().unwrap_or("unrecognized unit")
      let origin = if resolved is Some(_) {
        "matching saved factors"
      } else {
        "stored factors"
      }
      "\{value} \{unit} (\{origin})"
    }
    Unavailable => "unavailable"
    ScanningDisabled => "scanning disabled"
    Discrete => "not a supported analog reading"
    Unsupported(reason) => "not converted (\{reason})"
  }
  let state = match result.reported_state() {
    Some(Threshold(bits)) => "threshold status bits 0x\{sensor_hex(bits, 2)}"
    Some(Discrete(bits)) => {
      let suffix = if reading.status_bits.length() == 1 {
        " (only low byte supplied)"
      } else {
        ""
      }
      "discrete state bits 0x\{sensor_hex(bits, 4)}\{suffix}"
    }
    Some(Unavailable) => "unavailable"
    Some(ScanningDisabled) => "scanning disabled"
    Some(MissingStatus) => "not supplied"
    None => "event/reading type not decoded"
  }
  let lines = [
    "Saved Get Sensor Reading (matching fields, not current state or verified origin)",
    "  SDR record ID: 0x\{sensor_hex(result.record_id, 4)}",
    "  Sensor number: 0x\{result.sensor.number.to_hex()}",
    "  Event/reading type: 0x\{sensor_hex(result.sensor.event_type, 2)}",
    "  Flags: reading available \{available}, scanning \{scanning}, event messages \{events}",
    "  Reading: \{observed}",
    "  Status : \{state}",
    "  Reply data (raw): \{raw}",
  ]
  if resolved is Some(sample) {
    let raw_factors = [
      for byte_ in sample.factors.raw => byte_.to_hex()
    ].join("")
    lines.push("  Factor data (raw): \{raw_factors}")
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
