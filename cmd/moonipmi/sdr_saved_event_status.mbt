///|
async fn run_saved_sensor_event_status(
  sdr : String,
  request : String,
  reply : String,
) -> Unit {
  let stored = @ipmi.decode_saved_sensor_event_status(
    read_local_capture(sdr, 260L, "saved event-status SDR"),
    read_local_capture(request, 3L, "saved Get Sensor Event Status request"),
    read_local_capture(reply, 8L, "saved Get Sensor Event Status reply"),
  )
  let result = stored.reported
  let mode = if stored.auto_rearm_declared {
    "automatic re-arm (present-status format)"
  } else {
    "manual re-arm (latched-status format)"
  }
  let scan = if result.scanning_enabled { "enabled" } else { "disabled" }
  let messages = if result.messages_enabled { "enabled" } else { "disabled" }
  let state = if !result.state_available {
    "unavailable; masks not interpreted"
  } else if !result.scanning_enabled {
    "marked available with scanning disabled; masks kept raw"
  } else {
    "marked available in the saved reply"
  }
  let record = sensor_hex(stored.record_id, 4)
  let assertion = sdr_optional_mask_bytes(result.assertion_raw)
  let deassertion = sdr_optional_mask_bytes(result.deassertion_raw)
  let lines = [
    "Saved Get Sensor Event Status (not a current condition or verified origin)",
    "  SDR record ID: 0x\{record}",
    "  Sensor number: 0x\{stored.sensor_number.to_hex()}",
    "  SDR declares: \{mode}",
    "  Reply flags (raw): 0x\{stored.flags_raw.to_hex()}",
    "  Scanning: \{scan}",
    "  Event messages: \{messages}",
    "  State: \{state}",
    "  Assertion bytes (raw): \{assertion}",
    "  Deassertion bytes (raw): \{deassertion}",
  ]
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
