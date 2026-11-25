///|
async fn run_lan6_router_policy(client : @ipmi.Client, channel : Int32) -> Unit {
  let policy = client.lan6_router_policy(channel)
  let static_ = policy.static_enabled()
  let dynamic = policy.dynamic_enabled()
  let lines = [
    "IPv6 router address policy on channel \{channel} (reported, not active routes)",
    "  Revision (raw)       : 0x\{policy.revision.to_hex()}",
    "  Static source        : \{if static_ { "enabled" } else { "disabled" }}",
    "  Dynamic source       : \{if dynamic { "enabled" } else { "disabled" }}",
    "  Flags (raw)          : 0x\{policy.flags_raw.to_hex()}",
  ]
  if static_ && dynamic {
    lines.push("  Specified preference : static first (not verified)")
  }
  @stdio.stdout.write(lines.join("\n") + "\n")
}

///|
async fn run_lan6_router_slots(client : @ipmi.Client, channel : Int32) -> Unit {
  let slots = client.lan6_router_slots(channel)
  let capacity = match slots.capacity_raw {
    0 => "not supported (raw 0)"
    1 => "1 (below the standard minimum)"
    amount => "\{amount.to_int()} (reported capacity)"
  }
  @stdio.stdout.write(
    "IPv6 dynamic router info on channel \{channel} (not active router count)\n" +
    "  Revision (raw)       : 0x\{slots.revision.to_hex()}\n" +
    "  Info set capacity    : \{capacity}\n",
  )
}
