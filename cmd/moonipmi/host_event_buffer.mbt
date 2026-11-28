///|
async fn run_host_event_buffer_decode(path : String) -> Unit {
  let raw = read_local_capture(path, 16L, "host event buffer payload")
  let event = @ipmi.decode_host_buffered_event(raw)
  let id = match event.reported_sel_id() {
    Some(value) => "0x\{sensor_hex(value, 4)} (reported, not verified)"
    None => "not established (reserved raw record ID)"
  }
  let output = @utf8.encode(
      "Saved host event buffer record (no queue was read)\nReported SEL ID  : \{id}\n",
    ) +
    sel_get_text(event.record, false)
  @io.Writer::write(@stdio.stdout, output)
}
