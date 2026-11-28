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
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}

///|
async fn run_lan6_router_slots(client : @ipmi.Client, channel : Int32) -> Unit {
  let slots = client.lan6_router_slots(channel)
  let capacity = match slots.capacity_raw {
    0 => "not supported (raw 0)"
    1 => "1 (below the standard minimum)"
    amount => "\{amount.to_int()} (reported capacity)"
  }
  @io.Writer::write(@stdio.stdout,
    "IPv6 dynamic router info on channel \{channel} (not active router count)\n" +
    "  Revision (raw)       : 0x\{slots.revision.to_hex()}\n" +
    "  Info set capacity    : \{capacity}\n",
  )
}

///|
async fn run_lan6_router_prefix_status(
  client : @ipmi.Client,
  channel : Int32,
  index : Byte,
) -> Unit {
  let status = client.lan6_router_prefix_status(channel, index)
  let prefix = match status.prefix_length() {
    Some(length) => "\{length} bits"
    None =>
      if status.unspecified() {
        "unspecified dynamic address"
      } else {
        "unrecognized"
      }
  }
  @io.Writer::write(@stdio.stdout,
    "IPv6 dynamic router prefix on channel \{channel}, set \{status.index.to_int()} (reported)\n" +
    "  Revision (raw)       : 0x\{status.revision.to_hex()}\n" +
    "  Prefix Length        : \{prefix} (raw 0x\{status.length_raw.to_hex()})\n",
  )
}

///|
async fn run_lan6_router_hop_limit(
  client : @ipmi.Client,
  channel : Int32,
) -> Unit {
  let report = client.lan6_router_hop_limit(channel)
  let value = report
    .advertised_limit()
    .map(limit => limit.to_string())
    .unwrap_or("unspecified")
  @io.Writer::write(@stdio.stdout,
    "IPv6 router advertisement hop limit on channel \{channel} (not tied to a router set)\n" +
    "  Revision (raw)       : 0x\{report.revision.to_hex()}\n" +
    "  Hop Limit            : \{value} (raw 0x\{report.hop_limit_raw.to_hex()})\n",
  )
}
