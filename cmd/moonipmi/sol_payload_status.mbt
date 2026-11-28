///|
async fn run_sol_status(client : @ipmi.Client) -> Unit {
  let status = client.sol_payload_status()
  let capacity = status.simultaneous_capacity()
  let advertised = capacity
    .map(value => value.to_string())
    .unwrap_or("unrecognized")
  let instances = status.active_instances()
  let active = if instances.is_empty() {
    "none reported"
  } else {
    instances.map(value => value.to_string()).join(", ")
  }
  let lines = [
    "SOL payload activation status (reported, no session lookup)",
    "  Simultaneous capacity : \{advertised} (raw 0x\{status.capacity_raw.to_hex()})",
    "  Active instance IDs   : \{active}",
    "  Activation bitmap     : 0x\{sensor_hex(status.active_mask, 4)}",
  ]
  if capacity is Some(count) && instances.length() > count {
    lines.push("  Reported active count exceeds reported capacity")
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
