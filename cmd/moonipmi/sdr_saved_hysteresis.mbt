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
  @stdio.stdout.write([
    "Saved Get Sensor Hysteresis",
    "  SDR record ID: 0x\{sensor_hex(saved.record_id, 4)}",
    "  Sensor number: 0x\{saved.sensor_number.to_hex()}",
    "  Positive-going (raw counts): \{raw_count(saved.reported.positive_raw)}",
    "  Negative-going (raw counts): \{raw_count(saved.reported.negative_raw)}",
  ].join("\n") + "\n")
}
