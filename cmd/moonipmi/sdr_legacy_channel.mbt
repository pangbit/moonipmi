///|
async fn run_sdr_legacy_channel_decode(path : String) -> Unit {
  let raw = read_local_capture(path, 16L, "legacy SDR channel record")
  let info = @ipmi.decode_sdr_legacy_channel_info(raw)
  let output = [
    "Saved legacy SDR channel declarations (not current routes)\n",
    "  Record ID : 0x\{sensor_hex(info.record_id, 4)}\n",
  ]
  for channel in info.channels {
    let raw = channel.raw.to_hex()
    let name = channel.protocol_label().unwrap_or("unrecognized")
    let details = match channel.transmit_advertised() {
      Some(tx) => {
        let send = if tx { "advertised" } else { "not advertised" }
        let lun = match channel.receive_lun() {
          Some(value) => value.to_int().to_string()
          None if ((channel.raw >> 4) & 7) == 7 => "not associated"
          None => "unrecognized"
        }
        "; receive LUN: \{lun}; transmit: \{send}"
      }
      None => ""
    }
    output.push(
      "  Channel \{channel.index}: \{name}\{details} (raw 0x\{raw})\n",
    )
  }
  output.push(
    "  Messaging Interrupt (raw)   : 0x\{info.messaging_interrupt_raw.to_hex()}\n",
  )
  output.push(
    "  Event Buffer Interrupt (raw): 0x\{info.event_buffer_interrupt_raw.to_hex()}\n",
  )
  output.push(
    "  Reserved Tail (raw)          : 0x\{info.reserved_raw.to_hex()}\n",
  )
  @io.Writer::write(@stdio.stdout, output.join(""))
}
