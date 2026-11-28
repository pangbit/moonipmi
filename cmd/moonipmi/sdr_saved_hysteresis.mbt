///|
async fn run_stored_sensor_hysteresis(sdr : String) -> Unit {
  let stored = @ipmi.decode_stored_sensor_hysteresis(
    read_local_capture(sdr, 260L, "saved threshold sensor SDR"),
  )
  let lines = [
    "Saved SDR hysteresis declaration",
    "  SDR record ID: 0x\{sensor_hex(stored.record_id, 4)}",
    "  Sensor number: 0x\{stored.sensor_number.to_hex()}",
  ]
  match stored.declaration {
    NoneOrUnspecified => lines.push("  SDR declaration: none or unspecified (00b)")
    FixedCounts(counts) => {
      lines.push("  SDR declaration: fixed (11b)")
      lines.push("  Positive-going (raw counts): 0x\{counts.positive_raw.to_hex()}")
      lines.push("  Negative-going (raw counts): 0x\{counts.negative_raw.to_hex()}")
    }
    Readable | ReadableSettable => {
      let access = if stored.declaration is Readable { "readable (01b)" } else { "readable and settable (10b)" }
      lines.push("  SDR declaration: \{access}")
      lines.push("  For reported counts, use sdr decode-hysteresis <record-file> <request-file> <reply-file> with the saved exchange.")
    }
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}

///|
async fn run_saved_sensor_hysteresis(sdr : String, request : String, reply : String) -> Unit {
  let saved = @ipmi.decode_saved_sensor_hysteresis(
    read_local_capture(sdr, 260L, "saved threshold sensor SDR"),
    read_local_capture(request, 4L, "saved Get Sensor Hysteresis request"),
    read_local_capture(reply, 5L, "saved Get Sensor Hysteresis reply"),
  )
  let raw_count = fn(value : Byte) {
    if value == 0 { "0x00 (none or not applicable)" } else { "0x\{value.to_hex()}" }
  }
  @io.Writer::write(@stdio.stdout, [
    "Saved Get Sensor Hysteresis",
    "  SDR record ID: 0x\{sensor_hex(saved.record_id, 4)}",
    "  Sensor number: 0x\{saved.sensor_number.to_hex()}",
    "  Positive-going (raw counts): \{raw_count(saved.reported.positive_raw)}",
    "  Negative-going (raw counts): \{raw_count(saved.reported.negative_raw)}",
  ].join("\n") + "\n")
}
