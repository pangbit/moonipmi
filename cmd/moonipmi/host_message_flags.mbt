///|
fn host_message_flags_text(flags : @ipmi.HostMessageFlags) -> String {
  let lines = [
    "Saved host message flags (reported, no queue was read)\n",
    "  Flags (raw)                 : 0x\{flags.raw.to_hex()}\n",
  ]
  for
    (label, asserted) in [
      ("Receive Message Available", flags.receive_available()),
      ("Event Message Buffer Full", flags.event_buffer_full()),
      ("Watchdog Pre-timeout", flags.watchdog_pre_timeout()),
    ] {
    let text = if asserted { "reported" } else { "not reported" }
    lines.push("  \{label.pad_end(28, ' ')}: \{text}\n")
  }
  lines.join("")
}

///|
async fn run_host_message_flags_decode(path : String) -> Unit {
  let payload = read_local_capture(path, 1L, "host message flags payload")
  @io.Writer::write(@stdio.stdout,
    host_message_flags_text(@ipmi.decode_host_message_flags(payload)),
  )
}
