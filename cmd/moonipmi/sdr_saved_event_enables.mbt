///|
async fn run_saved_sensor_event_enables(
  sdr : String,
  request : String,
  reply : String,
) -> Unit {
  let saved = @ipmi.decode_saved_sensor_event_enables(
    read_local_capture(sdr, 260L, "saved event-enable SDR"),
    read_local_capture(request, 3L, "saved Get Sensor Event Enable request"),
    read_local_capture(reply, 8L, "saved Get Sensor Event Enable reply"),
  )
  let result = saved.reported
  let scan = if result.scanning_enabled { "enabled" } else { "disabled" }
  let messages = if result.messages_enabled { "enabled" } else { "disabled" }
  @io.Writer::write(@stdio.stdout, [
    "Saved Get Sensor Event Enable",
    "  SDR record ID: 0x\{sensor_hex(saved.record_id, 4)}",
    "  Sensor number: 0x\{saved.sensor_number.to_hex()}",
    "  Scanning: \{scan}",
    "  Event messages: \{messages}",
    "  Assertion enable bytes: \{sdr_optional_mask_bytes(result.assertion_raw)}",
    "  Deassertion enable bytes: \{sdr_optional_mask_bytes(result.deassertion_raw)}",
  ].join("\n") + "\n")
}
