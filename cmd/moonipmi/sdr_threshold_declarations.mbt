///|
async fn run_sdr_threshold_metadata(path : String) -> Unit {
  let stored = read_local_capture(path, 1064960L, "SDR capture")
  let levels : Array[(@ipmi.SdrThresholdLevel, String)] = [
    (LowerNoncritical, "Lower noncritical"),
    (LowerCritical, "Lower critical"),
    (LowerNonrecoverable, "Lower nonrecoverable"),
    (UpperNoncritical, "Upper noncritical"),
    (UpperCritical, "Upper critical"),
    (UpperNonrecoverable, "Upper nonrecoverable"),
  ]
  let lines : Array[String] = []
  for index, record in @ipmi.decode_sdr_capture(stored) {
    guard record.stored_threshold_declarations() is Some(data) else { continue }
    let record_id = sensor_hex(record.record_id, 4)
    let access = match data.access {
      NoAccess => "none"
      Readable => "readable"
      ReadableSettable => "readable and settable"
      FixedUnreadable => "fixed, not readable by command"
    }
    lines.append([
      "SDR record #\{index + 1} (ID 0x\{record_id}) threshold declarations (stored, not live)",
      "  Access: \{access} (capabilities 0x\{data.capabilities_raw.to_hex()})",
      "  Initialization flags (raw): 0x\{data.initialization_raw.to_hex()}",
      "  Masks (raw): assertion 0x\{sensor_hex(data.assertion_mask_raw, 4)}, deassertion 0x\{sensor_hex(data.deassertion_mask_raw, 4)}, access 0x\{sensor_hex(data.access_mask_raw, 4)}",
    ])
    for entry in levels {
      let (level, label) = entry
      let item = data.threshold(level)
      let compared = if item.comparison_status_declared { "yes" } else { "no" }
      let read = if item.readable_declared { "yes" } else { "no" }
      let set = if item.settable_declared { "yes" } else { "no" }
      let raw = item.stored_raw.to_hex()
      let origin = match item.value {
        Some(StoredFixed(_)) => "fixed"
        Some(StoredInitial(_)) => "initialization only"
        None => "no applicable stored value"
      }
      lines.push(
        "  \{label}: compare-status field \{compared}, readable \{read}, settable \{set}; \{origin} (raw 0x\{raw})",
      )
    }
  }
  if lines.is_empty() {
    @stdio.stdout.write("SDR capture: no Full threshold sensor records\n")
  } else {
    @stdio.stdout.write(lines.join("\n") + "\n")
  }
}
