///|
async fn run_sdr_repository_fragment_decode(path : String, raw~ : Bool) -> Unit {
  let data = read_local_capture(path, 3124L, "saved SDR repository capture")
  let result = @ipmi.decode_sdr_repository_fragment_capture(data)
  if raw {
    @io.Writer::write(@stdio.stdout, result.record.captured_bytes())
  } else {
    write_saved_repository_record(result, "Saved SDR repository record")
  }
}

///|
async fn read_repository_sdr_files(paths : Array[String]) -> Array[Bytes] {
  let captures = []
  for path in paths {
    captures.push(read_local_capture(path, 3124L, "saved SDR repository capture"))
  }
  captures
}

///|
fn saved_sdr_repository_timestamp(raw : UInt32) -> String {
  if raw == 0xffffffffU {
    "invalid or unspecified (0xffffffff)"
  } else if raw <= 0x20000000U {
    "\{raw} seconds (initialization-relative)"
  } else {
    "\{raw} seconds since 1970-01-01 (local time)"
  }
}

///|
async fn run_saved_sdr_repository_time(path : String) -> Unit {
  let reply = read_local_capture(path, 7L, "saved Get SDR Repository Time reply")
  let clock = @ipmi.decode_saved_sdr_repository_time(reply)
  let raw = clock.to_string(radix=16).pad_start(8, '0')
  @io.Writer::write(@stdio.stdout, [
    "Saved Get SDR Repository Time",
    "Clock reading (raw): 0x\{raw}",
    "Clock interpretation: \{saved_sdr_repository_timestamp(clock)}",
  ].join("\n") + "\n")
}

///|
async fn run_saved_sdr_repository_info(reply : String) -> Unit {
  let stored = read_local_capture(reply, 17L, "saved SDR Repository Info reply")
  let info = @ipmi.decode_saved_sdr_repository_info(stored)
  let space = match info.reported_free_space() {
    Full => "full (0 bytes)"
    ExactBytes(value) => "\{value} bytes"
    AtLeastBytes(value) => "at least \{value} bytes"
    Unspecified => "unspecified"
  }
  let overflow = if info.overflow_reported() {
    "set (an SDR could not be written for lack of space)"
  } else {
    "not set"
  }
  @io.Writer::write(@stdio.stdout, [
    "Saved Get SDR Repository Info",
    "Reported records: \{info.record_count}",
    "Reported free space: \{space}",
    "Repository overflow flag: \{overflow}",
    "Most recent addition: \{saved_sdr_repository_timestamp(info.last_addition)}",
    "Most recent erase: \{saved_sdr_repository_timestamp(info.last_erase)}",
  ].join("\n") + "\n")
}

///|
async fn run_sdr_repository_count(reply : String, paths : Array[String]) -> Unit {
  let info = read_local_capture(reply, 17L, "saved SDR Repository Info reply")
  let captures = read_repository_sdr_files(paths)
  let counts = @ipmi.compare_saved_sdr_repository_count(
    info, captures[:], same_repository_and_batch=true,
  )
  let verdict = if counts.reported_count == counts.saved_count { "equal" } else { "different" }
  @io.Writer::write(@stdio.stdout,
    "Saved SDR repository counts (same repository and batch declared by caller)\n" +
    "  Reported records: \{counts.reported_count}\n" +
    "  Saved chain records: \{counts.saved_count}\n" +
    "  Count comparison: \{verdict}\n",
  )
}

///|
async fn run_sdr_repository_chain(paths : Array[String], raw~ : Bool) -> Unit {
  let captures = read_repository_sdr_files(paths)
  let records = @ipmi.decode_sdr_repository_capture_chain(
    captures[:],
    same_repository_and_batch=true,
  )
  if raw {
    for entry in records {
      @io.Writer::write(@stdio.stdout, entry.record.captured_bytes())
    }
    return
  }
  @io.Writer::write(@stdio.stdout, "Saved SDR repository chain (same repository and batch declared by caller)\nSelector  Record ID  Next ID\n")
  for entry in records {
    let selector = sensor_hex(entry.initial_selector, 4)
    let id = sensor_hex(entry.record.record_id, 4)
    let next = sensor_hex(entry.next_record_id.unwrap_or(0xffff), 4)
    @io.Writer::write(@stdio.stdout, "0x\{selector}    0x\{id}     0x\{next}\n")
  }
}

///|
async fn run_saved_ssif_sdr_record(request : String, reply : String) -> Unit {
  let result = @ipmi.decode_saved_ssif_sdr_record(
    read_local_capture(request, 10L, "saved SSIF Get SDR request block"),
    read_local_capture(reply, 300L, "saved SSIF read blocks"),
  )
  write_saved_repository_record(result, "Saved SSIF Get SDR record")
}

///|
async fn write_saved_repository_record(
  result : @ipmi.SavedSdrRepositoryRecord,
  title : String,
) -> Unit {
  let selector = match result.initial_selector {
    0 => "first (0x0000)"
    0xffff => "last (0xffff)"
    code => "0x\{sensor_hex(code, 4)}"
  }
  let id = sensor_hex(result.record.record_id, 4)
  let kind = sensor_hex(result.record.record_type, 2)
  let next = result.next_record_id
    .map(value => "0x\{sensor_hex(value, 4)}")
    .unwrap_or("end marker (0xffff)")
  let raw = [ for byte_ in result.record.data => byte_.to_hex() ].join("")
  let lines = [
    "\{title} (locally reassembled, source not verified)",
    "  Request Selector: \{selector}",
    "  Record ID       : 0x\{id}",
    "  Next Record ID  : \{next}",
    "  Record Type     : 0x\{kind}",
    "  Raw Payload     : \{raw}",
  ]
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
