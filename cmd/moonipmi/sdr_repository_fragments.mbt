///|
async fn run_sdr_repository_fragment_decode(path : String, raw~ : Bool) -> Unit {
  let data = read_local_capture(path, 3124L, "saved SDR repository capture")
  let result = @ipmi.decode_sdr_repository_fragment_capture(data)
  if raw {
    @stdio.stdout.write(result.record.captured_bytes())
  } else {
    write_saved_repository_record(result, "Saved SDR repository record")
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
  @stdio.stdout.write(lines.join("\n") + "\n")
}
