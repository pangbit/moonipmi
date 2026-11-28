///|
async fn run_saved_sensor_type(sdr : String, request : String, reply : String) -> Unit {
  let saved = @ipmi.decode_saved_sensor_type(
    read_local_capture(sdr, 260L, "saved sensor SDR"),
    read_local_capture(request, 3L, "saved Get Sensor Type request"),
    read_local_capture(reply, 5L, "saved Get Sensor Type reply"),
  )
  let declared = saved.declared
  let reported = saved.reported
  let comparison = if saved.matches_sdr() { "match" } else { "different" }
  @io.Writer::write(@stdio.stdout, [
    "Saved Get Sensor Type",
    "  SDR record ID: 0x\{sensor_hex(saved.record_id, 4)}",
    "  Sensor number: 0x\{declared.number.to_hex()}",
    "  SDR sensor / event type: 0x\{sensor_hex(declared.sensor_type, 2)}/0x\{sensor_hex(declared.event_type, 2)}",
    "  Reply sensor / event type: 0x\{reported.sensor_type.to_hex()}/0x\{reported.event_type.to_hex()}",
    "  Reply event byte (raw): 0x\{reported.raw_event_type.to_hex()}",
    "  Comparison: \{comparison}",
  ].join("\n") + "\n")
}
