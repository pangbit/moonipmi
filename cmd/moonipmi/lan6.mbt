///|
enum Lan6Field {
  Support
  AddressingEnables
  AddressStatus
}

///|
fn lan6_flag_text(flags : Int32, mask : Int32) -> String {
  if (flags & mask) != 0 {
    "yes"
  } else {
    "no"
  }
}

///|
async fn run_lan6_print(
  client : @ipmi.Client,
  field : Lan6Field,
  channel : Int32,
) -> Int32 {
  @stdio.stderr.write("Getting parameter(s)...\n")
  let (name, minimum_length, response) = match field {
    Support => ("IPv6/IPv4 Support", 2, client.lan6_support_response(channel))
    AddressingEnables =>
      ("IPv6/IPv4 Addressing Enables", 2, client.lan6_enables_response(channel))
    AddressStatus => ("IPv6 Status", 4, client.lan6_status_response(channel))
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
  guard response.data.length() >= minimum_length else {
    @stdio.stderr.write("Failed to get \{name}: invalid response length\n")
    return 1
  }
  let value = response.data[1].to_int()
  let output = match field {
    Support =>
      "\{name}:\n" +
      "    IPv6 only: \{lan6_flag_text(value, 1)}\n" +
      "    IPv4 and IPv6: \{lan6_flag_text(value, 2)}\n" +
      "    IPv6 Destination Addresses for LAN alerting: \{lan6_flag_text(value, 4)}\n"
    AddressingEnables => {
      let mode = match value {
        0 => "ipv4"
        1 => "ipv6"
        2 => "both"
        _ => channel_unknown(value)
      }
      "\{name}: \{mode}\n"
    }
    AddressStatus => {
      let dynamic_max = response.data[2].to_int()
      let flags = response.data[3].to_int()
      "\{name}:\n" +
      "    Static address max:  \{value}\n" +
      "    Dynamic address max: \{dynamic_max}\n" +
      "    DHCPv6 support:      \{lan6_flag_text(flags, 1)}\n" +
      "    SLAAC support:       \{lan6_flag_text(flags, 2)}\n"
    }
  }
  @stdio.stdout.write(output)
  0
}
