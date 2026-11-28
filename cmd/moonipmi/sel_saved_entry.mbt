///|
async fn read_saved_sel_pair(request : String, reply : String) -> (Bytes, Bytes) {
  (
    read_local_capture(request, 8L, "saved Get SEL Entry request"),
    read_local_capture(reply, 21L, "saved Get SEL Entry reply"),
  )
}

///|
async fn read_saved_sel_exchanges(paths : Array[(String, String)]) -> Array[(Bytes, Bytes)] {
  let exchanges = []
  for (request, reply) in paths {
    exchanges.push(read_saved_sel_pair(request, reply))
  }
  exchanges
}

///|
fn saved_sel_info_timestamp(raw : UInt32) -> String {
  if raw == 0xffffffffU {
    "invalid or unspecified (0xffffffff)"
  } else if raw <= 0x20000000U {
    // §37.1 includes both endpoints of the initialization-relative range.
    "\{raw} seconds since SEL initialization"
  } else {
    "\{raw} seconds since 1970-01-01 (SEL local time)"
  }
}

///|
async fn run_saved_sel_time(clock_path : String, offset_path : String) -> Unit {
  let clock = @ipmi.decode_saved_sel_time(read_local_capture(clock_path, 7L, "saved Get SEL Time reply"))
  let reply = read_local_capture(offset_path, 5L, "saved Get SEL Time UTC Offset reply")
  let offset = @ipmi.decode_saved_sel_time_utc_offset_minutes(reply)
  let declared = match offset {
    Some(minutes) if minutes > 0 => "+\{minutes} minutes"
    Some(minutes) => "\{minutes} minutes"
    None => "unspecified"
  }
  let raw_clock = clock.to_string(radix=16).pad_start(8, '0')
  let raw_offset = reply[4].to_hex() + reply[3].to_hex()
  @io.Writer::write(@stdio.stdout, [
    "Saved SEL clock and UTC offset",
    "Clock reading (raw): 0x\{raw_clock}",
    "Clock interpretation: \{saved_sel_info_timestamp(clock)}",
    "Declared offset from UTC to SEL time: \{declared} (raw 0x\{raw_offset})",
  ].join("\n") + "\n")
}

///|
async fn run_saved_sel_info(reply : String) -> Unit {
  let stored = read_local_capture(reply, 17L, "saved Get SEL Info reply")
  let info = @ipmi.decode_saved_sel_info(stored)
  let overflow = if info.overflow_reported() {
    "set (events dropped for lack of space)"
  } else {
    "not set"
  }
  let free = if info.free_space == 0xffff {
    "at least 65535 bytes"
  } else {
    "\{info.free_space} bytes"
  }
  let addition = if info.last_addition == 0xffffffffU {
    "unavailable (0xffffffff, no entries ever added or retained time lost)"
  } else {
    saved_sel_info_timestamp(info.last_addition)
  }
  @io.Writer::write(@stdio.stdout, [
    "Saved Get SEL Info",
    "Reported entries: \{info.entries}",
    "Device overflow flag: \{overflow}",
    "Reported free space: \{free}",
    "Most recent addition: \{addition}",
    "Most recent erase: \{saved_sel_info_timestamp(info.last_erase)}",
  ].join("\n") + "\n")
}

///|
async fn run_saved_sel_count(reply : String, paths : Array[(String, String)]) -> Unit {
  let info = read_local_capture(reply, 17L, "saved Get SEL Info reply")
  let exchanges = read_saved_sel_exchanges(paths)
  let counts = @ipmi.compare_saved_sel_entry_count(info, exchanges[:], same_log_and_batch=true)
  let text = match counts {
    ReportedZeroOnly => "Reported entries: 0\nSaved entry chain: not supplied\n"
    Compared(reported~, saved~) => {
      let verdict = if reported == saved { "equal" } else { "different" }
      "Reported entries: \{reported}\nSaved chain entries: \{saved}\nCount comparison: \{verdict}\n"
    }
  }
  @io.Writer::write(@stdio.stdout, "Saved SEL counts (same log and batch declared by caller)\n" + text)
}

///|
async fn run_saved_sel_chain(paths : Array[(String, String)], raw~ : Bool) -> Unit {
  let exchanges = read_saved_sel_exchanges(paths)
  let entries = @ipmi.decode_saved_sel_entry_chain(exchanges[:], same_log_and_batch=true)
  if raw {
    for entry in entries {
      @io.Writer::write(@stdio.stdout, entry.record.raw)
    }
    return
  }
  @io.Writer::write(@stdio.stdout, "Saved SEL chain (same log and batch declared by caller)\nSelector  Record ID  Next ID\n")
  for entry in entries {
    let selector = sensor_hex(entry.requested_selector, 4)
    let id = sensor_hex(entry.record.record_id, 4)
    let next = sensor_hex(entry.next_record_id.unwrap_or(0xffff), 4)
    @io.Writer::write(@stdio.stdout, "0x\{selector}    0x\{id}     0x\{next}\n")
  }
}

///|
async fn run_saved_sel_entry(request : String, reply : String, raw~ : Bool) -> Unit {
  let (query, answer) = read_saved_sel_pair(request, reply)
  let entry = @ipmi.decode_saved_sel_entry(query, answer)
  if raw {
    @io.Writer::write(@stdio.stdout, entry.record.raw)
    return
  }
  let selector = match entry.requested_selector {
    0 => "first (0x0000)"
    0xffff => "last (0xffff)"
    id => "0x\{sensor_hex(id, 4)}"
  }
  let next = entry.next_record_id
    .map(id => "0x\{sensor_hex(id, 4)}")
    .unwrap_or("end marker (0xffff)")
  let heading = "Saved Get SEL Entry (matching fields, not verified origin)\n" +
    "Request Selector : \{selector}\nReported Next ID : \{next}\n"
  @io.Writer::write(@stdio.stdout,
    @utf8.encode(heading) + sel_capture_record_text(entry.record, false),
  )
}
