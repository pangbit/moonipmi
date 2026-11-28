///|
async fn run_saved_sensor_thresholds(sdr : String, request : String, reply : String) -> Unit {
  let saved = @ipmi.decode_saved_sensor_thresholds(
    read_local_capture(sdr, 260L, "saved threshold sensor SDR"),
    read_local_capture(request, 3L, "saved Get Sensor Thresholds request"),
    read_local_capture(reply, 10L, "saved Get Sensor Thresholds reply"),
  )
  let raw = saved.reported
  let record_id = sensor_hex(saved.record_id, 4)
  let access = sdr_threshold_access_label(saved.declared_access)
  let mask = sensor_hex(raw.readable_mask, 2)
  let lines = [
    "Saved Get Sensor Thresholds (matching fields, not live settings or verified origin)",
    "  SDR record ID: 0x\{record_id}",
    "  Sensor number: 0x\{saved.sensor_number.to_hex()}",
    "  SDR declared access: \{access} (raw 0x\{saved.capabilities_raw.to_hex()})",
    "  Reply readable mask (raw): 0x\{mask}",
  ]
  let raw_bytes = [
    raw.lower_noncritical, raw.lower_critical, raw.lower_nonrecoverable,
    raw.upper_noncritical, raw.upper_critical, raw.upper_nonrecoverable,
  ]
  for index, row in sdr_threshold_levels() {
    let (level, name) = row
    let value = match raw.reported_raw(level) {
      Some(byte_) => "0x\{byte_.to_hex()} (reported)"
      None => "not reported (raw 0x\{raw_bytes[index].to_hex()})"
    }
    lines.push("  \{name}: \{value}")
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
