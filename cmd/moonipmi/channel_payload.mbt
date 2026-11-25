///|
fn channel_payload_support_text(
  channel : Int32,
  support : @ipmi.ChannelPayloadSupport,
) -> String {
  let details = [
    ("Standard Mask", support.standard_mask),
    ("Session Setup Mask", support.session_setup_mask),
    ("OEM Mask", support.oem_mask),
    ("Reserved Mask (raw)", support.reserved_raw_mask),
  ]
  let lines = ["Channel \{channel} payload support (reported, not active)\n"]
  for (label, mask) in details {
    lines.push("  \{label.pad_end(20, ' ')}: 0x\{sensor_hex(mask, 4)}\n")
  }
  for
    (label, known) in [
      ("IPMI Messaging", support.ipmi_messaging_advertised()),
      ("Serial over LAN", support.serial_over_lan_advertised()),
    ] {
    let text = if known { "advertised" } else { "not advertised" }
    lines.push("  \{label.pad_end(20, ' ')}: \{text}\n")
  }
  lines.join("")
}

///|
fn channel_payload_version_text(
  channel : Int32,
  payload : @ipmi.StandardPayload,
  version : @ipmi.ChannelPayloadVersion,
) -> String {
  let name = match payload {
    IpmiMessaging => "IPMI Messaging"
    SerialOverLan => "Serial over LAN"
  }
  "Channel \{channel} \{name} payload format version (reported)\n" +
  "  Version : \{version.major}.\{version.minor} (raw 0x\{version.raw.to_hex()})\n"
}
