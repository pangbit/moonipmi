///|
enum Lan6Field {
  Support
  AddressingEnables
}

///|
async fn run_lan6_print(
  client : @ipmi.Client,
  field : Lan6Field,
  channel : Int32,
) -> Int32 {
  @stdio.stderr.write("Getting parameter(s)...\n")
  let (name, response) = match field {
    Support => ("IPv6/IPv4 Support", client.lan6_support_response(channel))
    AddressingEnables =>
      ("IPv6/IPv4 Addressing Enables", client.lan6_enables_response(channel))
  }
  if response.completion_code != 0 {
    let reason = match response.completion_code {
      0x80 => "Parameter not supported"
      0x81 => "Set already in progress"
      0x82 => "Parameter is read-only"
      0x83 => "Write-only parameter"
      code => completion_text(code, uppercase_hex=true)
    }
    @stdio.stderr.write("Failed to get \{name}: \{reason}\n")
    return 1
  }
  guard response.data.length() >= 2 else {
    @stdio.stderr.write("Failed to get \{name}: invalid response length\n")
    return 1
  }
  let value = response.data[1].to_int()
  let output = match field {
    Support => {
      let supported = fn(mask : Int32) {
        if (value & mask) != 0 {
          "yes"
        } else {
          "no"
        }
      }
      "\{name}:\n" +
      "    IPv6 only: \{supported(1)}\n" +
      "    IPv4 and IPv6: \{supported(2)}\n" +
      "    IPv6 Destination Addresses for LAN alerting: \{supported(4)}\n"
    }
    AddressingEnables => {
      let mode = match value {
        0 => "ipv4"
        1 => "ipv6"
        2 => "both"
        _ => channel_unknown(value)
      }
      "\{name}: \{mode}\n"
    }
  }
  @stdio.stdout.write(output)
  0
}
