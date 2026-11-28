///|
fn session_number(text : StringView) -> UInt32 raise {
  let text = text.trim_start(chars=" \t\n\r\u{b}\u{c}")
  let text = if text.has_prefix("+") { text[1:] } else { text }
  guard !text.has_prefix("-") else {
    raise CliError("invalid numeric argument")
  }
  let (base, digits) = if text.has_prefix("0x") || text.has_prefix("0X") {
    (16U, text[2:])
  } else if text.has_prefix("0") {
    (8U, text)
  } else {
    (10U, text)
  }
  guard !digits.is_empty() && digits.all(c => c.is_digit(base)) else {
    raise CliError("invalid numeric argument")
  }
  let mut value = 0U
  for c in digits {
    let digit = @string.parse_int(c.to_string(), radix=base.reinterpret_as_int()).reinterpret_as_uint()
    guard value <= (0xffffffffU - digit) / base else {
      raise CliError("numeric argument out of uint32 range")
    }
    value = value * base + digit
  }
  value
}

///|
fn session_activity(value : Int32) -> String {
  match value {
    0 => "IPMI Messaging session active"
    1 => "Callback Messaging session active"
    2 => "Dial-out Alert active"
    3 => "TAP Page Active"
    _ => channel_unknown(value)
  }
}

///|
fn session_text(info : @ipmi.SessionInfo, csv : Bool) -> String {
  let fields : Array[(String, String)] = [
    ("session handle", info.handle.to_string()),
    ("slot count", info.slot_count.to_string()),
    ("active sessions", info.active_count.to_string()),
  ]
  if info.details is Some(details) {
    fields.push(("user id", details.user_id.to_string()))
    fields.push(("privilege level", user_privilege(details.privilege_level)))
    fields.push(
      (
        "session type",
        if details.auxiliary != 0 {
          "IPMIv2/RMCP+"
        } else {
          "IPMIv1.5"
        },
      ),
    )
    fields.push(
      (
        "channel number",
        "0x" + details.channel.to_string(radix=16).pad_start(2, '0'),
      ),
    )
    match details.connection {
      Serial(activity~, destination~, console_ip~, console_port~) => {
        fields.push(
          ("Session/Channel Activity Type", session_activity(activity)),
        )
        fields.push(("Destination selector", destination.to_string()))
        fields.push(
          (
            "console ip",
            console_ip.to_array().map(b => b.to_int().to_string()).join("."),
          ),
        )
        if console_port is Some(port) {
          fields.push(("console port", port.to_string()))
        }
      }
      Lan(console_ip~, console_mac~, console_port~) => {
        fields.push(
          (
            "console ip",
            console_ip.to_array().map(b => b.to_int().to_string()).join("."),
          ),
        )
        fields.push(
          ("console mac", console_mac.to_array().map(b => b.to_hex()).join(":")),
        )
        fields.push(("console port", console_port.to_string()))
      }
      HeaderOnly => ()
    }
  }
  if csv {
    fields.map(field => field.1).join(",") + "\n"
  } else {
    fields
    .map(field => field.0.pad_end(30, ' ') + ": " + field.1 + "\n")
    .join("") +
    "\n"
  }
}

///|
async fn run_session_active(
  client : @ipmi.Client,
  selector : @ipmi.SessionSelector,
  csv : Bool,
) -> Unit {
  let info = client.session_info(selector~)
  @io.Writer::write(@stdio.stdout, session_text(info, csv))
}

///|
async fn run_session_all(client : @ipmi.Client, csv : Bool) -> Unit {
  let entries = client.sessions()
  let output = StringBuilder()
  for entry in entries {
    output.write_string(session_text(entry.info, csv))
  }
  @io.Writer::write(@stdio.stdout, output.to_string())
}
