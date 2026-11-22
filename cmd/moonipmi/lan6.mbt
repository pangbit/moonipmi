///|
enum Lan6Field {
  Support
  AddressingEnables
  AddressStatus
  StaticAddress(Byte)
}

///|
#borrow(address, out)
extern "C" fn ipv6_text_ffi(
  address : Bytes,
  length : Int32,
  out : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonipmi_ipv6_text"

///|
fn ipv6_text(address : BytesView) -> String raise {
  let input = Bytes::from_array(address.to_array())
  let out : FixedArray[Byte] = FixedArray::make(46, 0)
  let length = ipv6_text_ffi(input, input.length(), out, out.length())
  guard length > 0 && length < out.length() else {
    raise CliError("IPv6 address could not be formatted")
  }
  @utf8.decode(Bytes::from_array(out[:length]))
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
    StaticAddress(index) =>
      (
        "IPv6 Static Address",
        21,
        client.lan6_static_address_response(channel, index),
      )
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
    StaticAddress(index) => {
      let flags = response.data[2].to_int()
      let address = ipv6_text(response.data[3:19])
      let prefix = response.data[19].to_int()
      let status_code = response.data[20].to_int() & 15
      let status = match status_code {
        0 => "active"
        1 => "disabled"
        2 => "pending"
        3 => "failed"
        4 => "deprecated"
        5 => "invalid"
        _ => channel_unknown(status_code)
      }
      "\{name} \{index.to_int()}:\n" +
      "    Enabled:        \{lan6_flag_text(flags, 0x80)}\n" +
      "    Address:        \{address}/\{prefix}\n" +
      "    Status:         \{status}\n"
    }
  }
  @stdio.stdout.write(output)
  0
}
