///|
async fn run_saved_self_test(request : String, reply : String) -> Unit {
  let result = @ipmi.decode_saved_self_test(
    read_local_capture(request, 2L, "saved self-test request"),
    read_local_capture(reply, 5L, "saved self-test reply"),
  )
  let status = match result.status() {
    Passed => "passed"
    NotImplemented => "not implemented"
    Corrupted => "device error"
    FatalError => "fatal error"
    Reserved => "reserved"
    DeviceSpecific => "device specific"
  }
  let lines = [
    "Saved Get Self Test Results (not a test or verified current health)",
    "  Reported Result: \{status}",
    "  Code (raw)  : 0x\{result.code.to_byte().to_hex()}",
    "  Detail (raw): 0x\{result.detail.to_byte().to_hex()}",
  ]
  if result.corruption_flags() is Some(bits) {
    for
      bit, label in [
        "Controller firmware corruption", "Controller boot block corruption", "FRU Internal Use Area corruption",
        "Empty SDR repository", "IPMB not responding", "BMC FRU inaccessible", "SDR repository inaccessible",
        "SEL device inaccessible",
      ] {
      if (bits & (1 << bit)) != 0 {
        lines.push("  Reported: \{label}")
      }
    }
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
