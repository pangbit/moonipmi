///|
async fn run_saved_sel_entry(request : String, reply : String, raw~ : Bool) -> Unit {
  let entry = @ipmi.decode_saved_sel_entry(
    read_local_capture(request, 8L, "saved Get SEL Entry request"),
    read_local_capture(reply, 21L, "saved Get SEL Entry reply"),
  )
  if raw {
    @stdio.stdout.write(entry.record.raw)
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
  @stdio.stdout.write(
    @utf8.encode(heading) + sel_capture_record_text(entry.record, false),
  )
}
