///|
fn chassis_reported_address(raw : Int32) -> String {
  let hex = sensor_hex(raw, 2)
  if raw == 0 {
    "unspecified (raw 0x\{hex})"
  } else if (raw & 1) != 0 {
    "unrecognized (raw 0x\{hex})"
  } else {
    "declared 7-bit 0x\{sensor_hex(raw >> 1, 2)} (raw 0x\{hex})"
  }
}

///|
fn chassis_capabilities_text(info : @ipmi.ChassisCapabilities) -> String {
  let raw_flags = sensor_hex(info.flags, 2)
  let lines = [
    "Chassis capabilities (declarations, not current state)\n",
    "  Flags (raw)          : 0x\{raw_flags}\n",
  ]
  for
    (bit, label) in [
      (0, "Intrusion sensor"),
      (1, "Front-panel lockout"),
      (2, "Diagnostic interrupt"),
      (3, "Power interlock"),
    ] {
    let state = if (info.flags & (1 << bit)) != 0 {
      "advertised"
    } else {
      "not advertised"
    }
    lines.push("  \{label.pad_end(21, ' ')}: \{state}\n")
  }
  for
    (label, raw) in [
      ("FRU address", info.fru_address),
      ("SDR address", info.sdr_address),
      ("SEL address", info.sel_address),
      ("System mgmt address", info.system_management_address),
    ] {
    lines.push(
      "  \{label.pad_end(21, ' ')}: \{chassis_reported_address(raw)}\n",
    )
  }
  let bridge = info.bridge_address
    .map(chassis_reported_address)
    .unwrap_or("not reported")
  lines.push("  Bridge address       : \{bridge}\n")
  lines.join("")
}
