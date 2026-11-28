///|
fn sdr_calibration_raw(raw : Byte?) -> String {
  match raw {
    Some(code) => "0x\{code.to_hex()}"
    None => "not specified"
  }
}

///|
async fn run_sdr_calibration_decode(path : String) -> Unit {
  let stored = read_local_capture(path, 1064960L, "SDR capture")
  let lines : Array[String] = []
  for index, record in @ipmi.decode_sdr_capture(stored) {
    guard record.stored_calibration() is Some(data) else { continue }
    let record_id = sensor_hex(record.record_id, 4)
    let facts = data.conversion
    let raw = [ for byte_ in data.raw => byte_.to_hex() ].join("")
    let format = match data.analog_format {
      0 => "unsigned"
      1 => "one's complement"
      _ => "two's complement"
    }
    let direction = data.direction_label().unwrap_or("unrecognized")
    lines.append([
      "SDR record #\{index + 1} (ID 0x\{record_id}) calibration fields (stored, not measured)",
      "  Analog Format        : \{format}",
      "  Linearization (raw)  : 0x\{sensor_hex(facts.linearization, 2)}",
      "  Factors (stored)     : M \{facts.m}, B \{facts.b}, R exp \{facts.result_exponent}, B exp \{facts.b_exponent}",
      "  Tolerance (stored)   : \{data.tolerance_half_counts} half-counts",
      "  Accuracy (stored)    : \{data.accuracy_base_hundredths_percent} × 10^\{data.accuracy_exponent} hundredths of a percent",
      "  Direction (stored)   : \{direction} (raw 0x\{data.direction_raw.to_hex()})",
      "  Characteristics flags (raw): 0x\{data.characteristics_flags_raw.to_hex()}",
      "  Nominal (raw)        : \{sdr_calibration_raw(data.nominal_raw)}",
      "  Normal maximum (raw) : \{sdr_calibration_raw(data.normal_max_raw)}",
      "  Normal minimum (raw) : \{sdr_calibration_raw(data.normal_min_raw)}",
      "  Sensor bounds (raw)  : min 0x\{data.sensor_min_raw.to_hex()}, max 0x\{data.sensor_max_raw.to_hex()}",
      "  Source Bytes         : \{raw}",
    ])
  }
  if lines.is_empty() {
    @io.Writer::write(@stdio.stdout, "SDR capture: no Full analog sensor calibration records\n")
  } else {
    @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
  }
}
