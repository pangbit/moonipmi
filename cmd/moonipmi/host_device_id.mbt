///|
async fn run_host_device_id_decode(
  kind : @ipmi.HostInterfaceKind,
  request_path : String,
  reply_path : String,
) -> Unit {
  let request = read_local_capture(request_path, 4L, "host Device ID request")
  let reply = read_local_capture(reply_path, 256L, "host Device ID reply")
  let exchange = @ipmi.decode_host_device_id_exchange(kind, request, reply)
  let transport = match exchange.kind {
    Kcs => "KCS"
    Smic => "SMIC"
    Bt => "BT"
    Ssif => "SSIF"
  }
  let sequence = exchange.bt_sequence
    .map(value => "0x\{value.to_hex()}")
    .unwrap_or("not on wire")
  let data = exchange.reported
  let bytes = [ for byte_ in exchange.response_data => byte_.to_hex() ].join("")
  let id = sensor_hex(data.device_id, 2)
  let lines = [
    "Saved \{transport} Get Device ID frames (matching fields, not verified hardware)",
    "  Sequence (recorded): \{sequence}",
    "  Device ID          : 0x\{id}",
    "  IPMI Version       : \{data.ipmi_major.to_string(radix=16)}.\{data.ipmi_minor.to_string(radix=16)}",
    "  Manufacturer ID    : \{data.manufacturer_id}",
    "  Product ID         : 0x\{sensor_hex(data.product_id, 4)}",
    "  Reply Data (raw)   : \{bytes}",
  ]
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
