///|
enum LanReadResult {
  Value(Bytes)
  Empty
  Failed
}

///|
fn lan_label(parameter : @ipmi.LanParameter) -> String {
  match parameter {
    SetInProgress => "Set in Progress"
    AuthenticationSupport => "Auth Type Support"
    AuthenticationEnables => "Auth Type Enable"
    AddressSource => "IP Address Source"
    Address => "IP Address"
    SubnetMask => "Subnet Mask"
    MacAddress => "MAC Address"
    SnmpCommunity => "SNMP Community String"
    IpHeader => "IP Header"
    ArpControl => "BMC ARP Control"
    GratuitousArpInterval => "Gratituous ARP Intrvl"
    DefaultGatewayAddress => "Default Gateway IP"
    DefaultGatewayMac => "Default Gateway MAC"
    BackupGatewayAddress => "Backup Gateway IP"
    BackupGatewayMac => "Backup Gateway MAC"
    VlanId => "802.1q VLAN ID"
    VlanPriority => "802.1q VLAN Priority"
    CipherSuiteCount => "RMCP+ Cipher Suite Count"
    CipherSuites => "RMCP+ Cipher Suites"
    CipherPrivileges => "Cipher Suite Priv Max"
    BadPasswordThreshold => "Bad Password Threshold"
  }
}

///|
async fn print_lan_line(label : String, value : String) -> Unit {
  @io.Writer::write(@stdio.stdout, "\{label.pad_end(24, ' ')}: \{value}\n")
}

///|
fn require_lan_data(
  parameter : @ipmi.LanParameter,
  data : Bytes,
  size : Int32,
) -> Unit raise CliError {
  guard data.length() >= size else {
    raise CliError(
      "Get LAN Parameter '\{lan_label(parameter)}' returned only \{data.length()} data bytes",
    )
  }
}

///|
fn lan_ipv4_text(data : Bytes) -> String {
  [ for byte in data[0:4] => byte.to_int().to_string() ].join(".")
}

///|
fn lan_mac_text(data : Bytes) -> String {
  [ for byte in data[0:6] => byte.to_hex() ].join(":")
}

///|
fn lan_auth_text(flags : Int32) -> String {
  let output = StringBuilder()
  for
    (bit, name) in [
      (0, "NONE "),
      (1, "MD2 "),
      (2, "MD5 "),
      (4, "PASSWORD "),
      (5, "OEM "),
    ] {
    if (flags & (1 << bit)) != 0 {
      output.write_string(name)
    }
  }
  output.to_string()
}

///|
async fn print_snmp_community(data : Bytes) -> Unit {
  let mut length = 0
  while length < data.length() && data[length] != 0 {
    length += 1
  }
  @io.Writer::write(@stdio.stdout,
    @utf8.encode("SNMP Community String".pad_end(24, ' ') + ": ") +
    Bytes::from_array(data[0:length].to_array()) +
    b"\n",
  )
}

///|
fn lan_privilege_symbol(privilege : Int32) -> String {
  match privilege {
    1 => "c"
    2 => "u"
    3 => "o"
    4 => "a"
    5 => "O"
    _ => "X"
  }
}

///|
async fn print_lan_field(
  parameter : @ipmi.LanParameter,
  data : Bytes,
  cipher_count : Int32,
) -> Unit {
  match parameter {
    SetInProgress => {
      require_lan_data(parameter, data, 1)
      let states = [
        "Set Complete", "Set In Progress", "Commit Write", "Reserved",
      ]
      print_lan_line(lan_label(parameter), states[data[0].to_int() & 3])
    }
    AuthenticationSupport => {
      require_lan_data(parameter, data, 1)
      print_lan_line(lan_label(parameter), lan_auth_text(data[0].to_int()))
    }
    AuthenticationEnables => {
      require_lan_data(parameter, data, 5)
      for
        index, role in [
          "Callback : ", "User     : ", "Operator : ", "Admin    : ", "OEM      : ",
        ] {
        print_lan_line(
          if index == 0 {
            lan_label(parameter)
          } else {
            ""
          },
          role + lan_auth_text(data[index].to_int()),
        )
      }
    }
    AddressSource => {
      require_lan_data(parameter, data, 1)
      let sources = [
        "Unspecified", "Static Address", "DHCP Address", "BIOS Assigned Address",
      ]
      let source = data[0].to_int() & 15
      print_lan_line(
        lan_label(parameter),
        if source < sources.length() {
          sources[source]
        } else {
          "Other"
        },
      )
    }
    Address | SubnetMask | DefaultGatewayAddress | BackupGatewayAddress => {
      require_lan_data(parameter, data, 4)
      print_lan_line(lan_label(parameter), lan_ipv4_text(data))
    }
    MacAddress | DefaultGatewayMac | BackupGatewayMac => {
      require_lan_data(parameter, data, 6)
      print_lan_line(lan_label(parameter), lan_mac_text(data))
    }
    SnmpCommunity => print_snmp_community(data)
    IpHeader => {
      require_lan_data(parameter, data, 3)
      print_lan_line(
        lan_label(parameter),
        "TTL=0x\{data[0].to_hex()} Flags=0x\{(data[1].to_int() & 0xe0).to_byte().to_hex()} Precedence=0x\{(data[2].to_int() & 0xe0).to_byte().to_hex()} TOS=0x\{(data[2].to_int() & 0x1e).to_byte().to_hex()}",
      )
    }
    ArpControl => {
      require_lan_data(parameter, data, 1)
      let flags = data[0].to_int()
      print_lan_line(
        lan_label(parameter),
        "ARP Responses \{if (flags & 2) != 0 { "En" } else { "Dis" }}abled, Gratuitous ARP \{if (flags & 1) != 0 { "En" } else { "Dis" }}abled",
      )
    }
    GratuitousArpInterval => {
      require_lan_data(parameter, data, 1)
      print_lan_line(
        lan_label(parameter),
        "\{(data[0].to_int() + 1) / 2}.0 seconds",
      )
    }
    VlanId => {
      require_lan_data(parameter, data, 2)
      let flags = data[1].to_int()
      print_lan_line(
        lan_label(parameter),
        if (flags & 0x80) != 0 {
          (((flags & 15) << 8) | data[0].to_int()).to_string()
        } else {
          "Disabled"
        },
      )
    }
    VlanPriority => {
      require_lan_data(parameter, data, 1)
      print_lan_line(lan_label(parameter), (data[0].to_int() & 7).to_string())
    }
    CipherSuiteCount => require_lan_data(parameter, data, 1)
    CipherSuites =>
      if data.length() > 17 {
        print_lan_line(lan_label(parameter), "None")
      } else {
        let count = cipher_count.min(16)
        guard count == 0 || data.length() >= count + 1 else {
          raise CliError(
            "RMCP+ Cipher Suites are shorter than the advertised count",
          )
        }
        print_lan_line(
          lan_label(parameter),
          [
            for index in 0..<count => data[index + 1].to_int().to_string()
          ].join(","),
        )
      }
    CipherPrivileges =>
      if data.length() != 9 {
        print_lan_line(lan_label(parameter), "Not Available")
      } else {
        print_lan_line(
          lan_label(parameter),
          [
            for index in 0..<15 => {
              let flags = data[1 + index / 2].to_int()
              lan_privilege_symbol((flags >> (index % 2 * 4)) & 15)
            }
          ].join(""),
        )
        for
          legend in [
            "    X=Cipher Suite Unused", "    c=CALLBACK", "    u=USER", "    o=OPERATOR",
            "    a=ADMIN", "    O=OEM",
          ] {
          print_lan_line("", legend)
        }
      }
    BadPasswordThreshold =>
      if data.length() != 6 {
        print_lan_line(lan_label(parameter), "Not Available")
      } else {
        print_lan_line(lan_label(parameter), data[1].to_int().to_string())
        print_lan_line(
          "Invalid password disable",
          if (data[0].to_int() & 1) != 0 {
            "yes"
          } else {
            "no"
          },
        )
        print_lan_line(
          "Attempt Count Reset Int.",
          ((data[2].to_int() | (data[3].to_int() << 8)) * 10).to_string(),
        )
        print_lan_line(
          "User Lockout Interval",
          ((data[4].to_int() | (data[5].to_int() << 8)) * 10).to_string(),
        )
      }
  }
}

///|
fn lan_read_result(
  parameter : @ipmi.LanParameter,
  response : @ipmi.Response,
) -> LanReadResult raise CliError {
  if response.completion_code == 0 {
    guard response.data.length() >= 1 else {
      raise CliError("LAN parameter has an invalid response length")
    }
    Value(Bytes::from_array(response.data[1:].to_array()))
  } else if parameter == VlanId || parameter == VlanPriority {
    Empty
  } else {
    Failed
  }
}

///|
// None means the successful response did not contain valid channel information.
async fn lan_print_channel_is_lan(response : @ipmi.Response) -> Bool? {
  match response.completion_code {
    0 => {
      let info = response.channel_info() catch { _ => return None }
      Some(info.medium == 4 || info.medium == 6)
    }
    0xcc => Some(false)
    code => {
      @io.Writer::write(@stdio.stderr,
        "Get Channel Info command failed: \{completion_text(code, uppercase_hex=true)}\n",
      )
      Some(false)
    }
  }
}

///|
async fn find_lan_print_channel(client : @ipmi.Client) -> Int32? {
  // The reference probes channels 1 through 13 when no channel is specified.
  for channel in 1..<14 {
    let response = client.lan_channel_info_response(channel)
    if lan_print_channel_is_lan(response) is Some(true) {
      return Some(channel)
    }
  }
  None
}

///|
async fn invalid_lan_channel(channel : Int32) -> Int32 {
  @io.Writer::write(@stdio.stderr, "Invalid channel: \{channel}\n")
  1
}

///|
async fn lan_print_body(client : @ipmi.Client, channel : Int32?) -> Int32 {
  let selected = match channel {
    Some(value) => value
    None =>
      match find_lan_print_channel(client) {
        Some(value) => value
        None => return invalid_lan_channel(0)
      }
  }
  for attempt in 0..<2 {
    let response = client.lan_channel_info_response(selected) catch {
      _ => return invalid_lan_channel(selected)
    }
    guard lan_print_channel_is_lan(response) is Some(is_lan) else {
      return invalid_lan_channel(selected)
    }
    if !is_lan {
      if attempt == 0 {
        return invalid_lan_channel(selected)
      }
      @io.Writer::write(@stdio.stderr, "Channel \{selected} is not a LAN channel\n")
      return 1
    }
  }
  let parameters = [
    @ipmi.LanParameter::SetInProgress,
    AuthenticationSupport,
    AuthenticationEnables,
    AddressSource,
    Address,
    SubnetMask,
    MacAddress,
    SnmpCommunity,
    IpHeader,
    ArpControl,
    GratuitousArpInterval,
    DefaultGatewayAddress,
    DefaultGatewayMac,
    BackupGatewayAddress,
    BackupGatewayMac,
    VlanId,
    VlanPriority,
    CipherSuiteCount,
    CipherSuites,
    CipherPrivileges,
    BadPasswordThreshold,
  ]
  let mut cipher_count = 0
  for parameter in parameters {
    match
      lan_read_result(
        parameter,
        client.lan_parameter_response(parameter, channel=selected),
      ) {
      Failed => return 1
      Empty => ()
      Value(data) => {
        if parameter == CipherSuiteCount {
          require_lan_data(parameter, data, 1)
          cipher_count = data[0].to_int()
        }
        print_lan_field(parameter, data, cipher_count)
      }
    }
  }
  0
}

///|
async fn run_lan_print(client : @ipmi.Client, channel : Int32?) -> Int32 {
  @async.with_timeout(10000, async fn() { lan_print_body(client, channel) })
}
