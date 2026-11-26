///|
async fn run_device_sdr_fragment_decode(path : String) -> Unit {
  let data = read_local_capture(path, 3124L, "saved Device SDR capture")
  let result = @ipmi.decode_device_sdr_fragment_capture(data)
  let id = sensor_hex(result.record.record_id, 4)
  let kind = sensor_hex(result.record.record_type, 2)
  let next = result.next_record_id
    .map(value => "0x\{sensor_hex(value, 4)}")
    .unwrap_or("end marker (0xffff)")
  let raw = [ for byte_ in result.record.data => byte_.to_hex() ].join("")
  let lines = [
    "Saved Device SDR (locally reassembled, source not verified)",
    "  Record ID       : 0x\{id}",
    "  Next Record ID  : \{next}",
    "  Record Type     : 0x\{kind}",
    "  Raw Payload     : \{raw}",
  ]
  @stdio.stdout.write(lines.join("\n") + "\n")
}

///|
async fn read_device_sdr_files(paths : Array[String]) -> Array[Bytes] {
  let captures = []
  for path in paths {
    captures.push(read_local_capture(path, 3124L, "saved Device SDR capture"))
  }
  captures
}

///|
async fn read_saved_device_sdr_info(
  request : String,
  reply : String,
) -> @ipmi.DeviceSdrInfo {
  @ipmi.decode_saved_device_sdr_info(
    read_local_capture(request, 3L, "saved Device SDR Info request"),
    read_local_capture(reply, 9L, "saved Device SDR Info reply"),
  )
}

///|
async fn run_device_sdr_info_comparison(
  before_request : String,
  before_reply : String,
  after_request : String,
  after_reply : String,
) -> Unit {
  let before = read_saved_device_sdr_info(before_request, before_reply)
  let after = read_saved_device_sdr_info(after_request, after_reply)
  let result = before.compare(after, same_device_and_lun=true)
  let scope = match result.scope {
    DeviceRecords => "device SDR records"
    LocalLunSensors => "sensors on LUN 0"
  }
  let (prior, current, verdict) = match result.indicator {
    Same(raw) => (Some(raw), Some(raw), "equal")
    Different(before~, after~) => (Some(before), Some(after), "different")
    Missing(before~, after~) => (before, after, "not comparable")
  }
  let show = fn(value : UInt32?) {
    value.map(raw => raw.to_string()).unwrap_or("not reported")
  }
  @stdio.stdout.write(
    "Saved Device SDR Info (same device and LUN declared by caller)\n" +
    "  Count scope: \{scope}\n" +
    "  Before count: \{result.before_count.to_int()}\n" +
    "  After count: \{result.after_count.to_int()}\n" +
    "  Before change indicator (raw): \{show(prior)}\n" +
    "  After change indicator (raw): \{show(current)}\n" +
    "  Indicator comparison: \{verdict}\n",
  )
}

///|
async fn run_device_sdr_count(request : String, reply : String, paths : Array[String]) -> Unit {
  let info = read_saved_device_sdr_info(request, reply)
  let captures = read_device_sdr_files(paths)
  let counts = info.compare_chain_count(captures[:], same_device_and_batch=true)
  let comparison = if counts.matches() { "equal" } else { "different" }
  @stdio.stdout.write(
    "Saved Device SDR counts (same device and batch declared by caller)\n" +
    "  Reported records: \{counts.reported_count.to_int()}\n" +
    "  Saved chain records: \{counts.saved_count}\n" +
    "  Count comparison: \{comparison}\n",
  )
}

///|
async fn run_device_sdr_chain(paths : Array[String]) -> Unit {
  let captures = read_device_sdr_files(paths)
  let records = @ipmi.decode_device_sdr_capture_chain(captures[:], same_device_and_batch=true)
  @stdio.stdout.write("Saved Device SDR chain (same device and batch declared by caller)\nRecord ID  Next ID  Type\n")
  for entry in records {
    let id = sensor_hex(entry.record.record_id, 4)
    let next = sensor_hex(entry.next_record_id.unwrap_or(0xffff), 4)
    let kind = sensor_hex(entry.record.record_type, 2)
    @stdio.stdout.write("0x\{id}     0x\{next}   0x\{kind}\n")
  }
}
