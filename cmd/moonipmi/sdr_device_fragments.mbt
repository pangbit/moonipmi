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
