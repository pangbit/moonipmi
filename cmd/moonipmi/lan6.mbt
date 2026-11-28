///|
enum Lan6Field {
  Support
  AddressingEnables
  TrafficClass
  StaticHops
  FlowLabel
  AddressStatus
  StaticAddress(Byte)
  DynamicAddress(Byte)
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
fn lan6_address_record_text(
  name : String,
  index : Byte,
  first_line : String,
  data : Bytes,
) -> String raise {
  let address = ipv6_text(data[3:19])
  let prefix = data[19].to_int()
  let status = match data[20].to_int() & 15 {
    0 => "active"
    1 => "disabled"
    2 => "pending"
    3 => "failed"
    4 => "deprecated"
    5 => "invalid"
    code => channel_unknown(code)
  }
  "\{name} \{index.to_int()}:\n" +
  first_line +
  "\n" +
  "    Address:        \{address}/\{prefix}\n" +
  "    Status:         \{status}\n"
}

///|
async fn run_lan6_print(
  client : @ipmi.Client,
  field : Lan6Field,
  channel : Int32,
) -> Int32 {
  @io.Writer::write(@stdio.stderr, "Getting parameter(s)...\n")
  let (name, minimum_length, response) = match field {
    Support => ("IPv6/IPv4 Support", 2, client.lan6_support_response(channel))
    AddressingEnables =>
      ("IPv6/IPv4 Addressing Enables", 2, client.lan6_enables_response(channel))
    TrafficClass =>
      (
        "IPv6 Header Traffic Class",
        2,
        client.lan6_traffic_class_response(channel),
      )
    StaticHops =>
      (
        "IPv6 Header Static Hop Limit",
        2,
        client.lan6_static_hops_response(channel),
      )
    FlowLabel =>
      ("IPv6 Header Flow Label", 4, client.lan6_flow_label_response(channel))
    AddressStatus => ("IPv6 Status", 4, client.lan6_status_response(channel))
    StaticAddress(index) =>
      (
        "IPv6 Static Address",
        21,
        client.lan6_static_address_response(channel, index),
      )
    DynamicAddress(index) =>
      (
        "IPv6 Dynamic Address",
        21,
        client.lan6_dynamic_address_response(channel, index),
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
    @io.Writer::write(@stdio.stderr, "Failed to get \{name}: \{reason}\n")
    return 1
  }
  guard response.data.length() >= minimum_length else {
    @io.Writer::write(@stdio.stderr, "Failed to get \{name}: invalid response length\n")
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
    TrafficClass | StaticHops => "\{name}: \{value}\n"
    FlowLabel => {
      let label = (value << 16) |
        (response.data[2].to_int() << 8) |
        response.data[3].to_int()
      "\{name}: \{label}\n"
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
      let enabled = lan6_flag_text(response.data[2].to_int(), 0x80)
      lan6_address_record_text(
        name,
        index,
        "    Enabled:        \{enabled}",
        response.data,
      )
    }
    DynamicAddress(index) => {
      let source = match response.data[2].to_int() & 15 {
        0 => "static"
        1 => "SLAAC"
        2 => "DHCPv6"
        code => channel_unknown(code)
      }
      lan6_address_record_text(
        name,
        index,
        "    Source/Type:    \{source}",
        response.data,
      )
    }
  }
  @io.Writer::write(@stdio.stdout, output)
  0
}
