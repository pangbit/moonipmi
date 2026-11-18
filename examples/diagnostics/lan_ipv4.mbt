///|
fn lan_ipv4_field_json(field : @ipmi.LanIpv4Field) -> Json {
  {
    "parameter": field.parameter.selector().to_int(),
    "revision": field.revision,
    "data": byte_json(field.data),
    "raw": byte_json(field.raw),
  }
}

///|
async fn run_lan_ipv4_case(
  client : @ipmi.Client,
  parts : Array[StringView],
) -> Unit {
  guard parts.length() == 3 else { fail("missing LAN IPv4 parameters") }
  let channel = @string.parse_int(parts[1])
  if parts[0] == "lan-ipv4-parameter" {
    let p = match @string.parse_int(parts[2]) {
      4 => @ipmi.LanIpv4Parameter::AddressSource
      3 => @ipmi.LanIpv4Parameter::Address
      6 => @ipmi.LanIpv4Parameter::SubnetMask
      5 => @ipmi.LanIpv4Parameter::MacAddress
      12 => @ipmi.LanIpv4Parameter::DefaultGatewayAddress
      13 => @ipmi.LanIpv4Parameter::DefaultGatewayMac
      14 => @ipmi.LanIpv4Parameter::BackupGatewayAddress
      15 => @ipmi.LanIpv4Parameter::BackupGatewayMac
      20 => @ipmi.LanIpv4Parameter::VlanId
      21 => @ipmi.LanIpv4Parameter::VlanPriority
      _ => fail("unsupported LAN IPv4 parameter")
    }
    println(
      lan_ipv4_field_json(client.lan_ipv4_parameter(p, channel~)).stringify(),
    )
  } else {
    let c = client.lan_ipv4_configuration(
      channel,
      timeout_ms=@string.parse_int(parts[2]),
    )
    let vlan : Json = match c.vlan {
      Some(v) => { "enabled": v.enabled, "id": v.id }
      None => Json::null()
    }
    let value : Json = {
      "source": c.address_source,
      "address": byte_json(c.address),
      "subnet": byte_json(c.subnet_mask),
      "mac": byte_json(c.mac_address),
      "gateway": byte_json(c.default_gateway_address),
      "gateway_mac": byte_json(c.default_gateway_mac),
      "backup_gateway": byte_json(c.backup_gateway_address),
      "backup_gateway_mac": byte_json(c.backup_gateway_mac),
      "vlan": vlan,
      "priority": optional_int(c.vlan_priority),
      "parameters": Json::array(
        c.parameters.map(r => {
          let field = match r.field {
            Some(f) => lan_ipv4_field_json(f)
            None => Json::null()
          }
          let value : Json = {
            "parameter": r.parameter.selector().to_int(),
            "completion": r.completion_code,
            "field": field,
            "raw": byte_json(r.raw),
          }
          value
        }),
      ),
    }
    println(value.stringify())
  }
}
