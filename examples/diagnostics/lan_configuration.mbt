///|
fn lan_parameter_field_json(field : @ipmi.LanParameterField) -> Json {
  {
    "parameter": field.parameter.selector().to_int(),
    "revision": field.revision,
    "data": byte_json(field.data),
    "raw": byte_json(field.raw),
  }
}

///|
fn lan_configuration_json(parameters : Array[@ipmi.LanParameterResult]) -> Json {
  Json::array(
    parameters.map(r => {
      let field = match r.field {
        Some(f) => lan_parameter_field_json(f)
        None => Json::null()
      }
      let entry : Json = {
        "parameter": r.parameter.selector().to_int(),
        "completion": r.completion_code,
        "field": field,
        "raw": byte_json(r.raw),
      }
      entry
    }),
  )
}

///|
async fn run_lan_configuration_case(
  client : @ipmi.Client,
  parts : Array[StringView],
) -> Unit {
  guard parts.length() == 3 else { fail("missing LAN parameters") }
  let channel = @string.parse_int(parts[1])
  if parts[0] == "lan-parameter" {
    let parameter : @ipmi.LanParameter = match @string.parse_int(parts[2]) {
      0 => SetInProgress
      1 => AuthenticationSupport
      2 => AuthenticationEnables
      3 => Address
      4 => AddressSource
      5 => MacAddress
      6 => SubnetMask
      7 => IpHeader
      10 => ArpControl
      11 => GratuitousArpInterval
      12 => DefaultGatewayAddress
      13 => DefaultGatewayMac
      14 => BackupGatewayAddress
      15 => BackupGatewayMac
      16 => SnmpCommunity
      20 => VlanId
      21 => VlanPriority
      22 => CipherSuiteCount
      23 => CipherSuites
      24 => CipherPrivileges
      26 => BadPasswordThreshold
      _ => fail("unsupported LAN parameter")
    }
    println(
      lan_parameter_field_json(client.lan_parameter(parameter, channel~)).stringify(),
    )
  } else {
    let parameters = client.lan_configuration(
      channel,
      timeout_ms=@string.parse_int(parts[2]),
    )
    println(lan_configuration_json(parameters).stringify())
  }
}
