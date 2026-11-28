///|
async fn run_sdr_compact_sharing(path : String) -> Unit {
  let record = @ipmi.decode_sdr_record(
    read_local_capture(path, 260L, "saved Compact SDR"),
  )
  guard record.stored_compact_sharing() is Some(sharing) else {
    raise CliError("expected one saved Compact Sensor SDR")
  }
  let code = sharing.modifier_type_raw.to_int()
  let label = sharing.modifier_label().unwrap_or("unassigned")
  @io.Writer::write(@stdio.stdout, [
    "Saved Compact SDR 0x\{sensor_hex(record.record_id, 4)}",
    "Share count (stored): \{sharing.share_count}",
    "ID suffix type: \{label} (code \{code})",
    "ID suffix starting offset: \{sharing.modifier_offset}",
    "Entity instance increments: \{sharing.entity_instance_increments}",
  ].join("\n") + "\n")
}
