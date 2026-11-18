///|
#derive(Eq, @debug.Debug)
pub(all) enum LanIpv4Parameter {
  AddressSource
  Address
  SubnetMask
  MacAddress
  DefaultGatewayAddress
  DefaultGatewayMac
  BackupGatewayAddress
  BackupGatewayMac
  VlanId
  VlanPriority
}

///|
pub fn LanIpv4Parameter::selector(self : LanIpv4Parameter) -> Byte {
  match self {
    AddressSource => 4
    Address => 3
    SubnetMask => 6
    MacAddress => 5
    DefaultGatewayAddress => 12
    DefaultGatewayMac => 13
    BackupGatewayAddress => 14
    BackupGatewayMac => 15
    VlanId => 20
    VlanPriority => 21
  }
}

///|
fn LanIpv4Parameter::data_size(self : LanIpv4Parameter) -> Int32 {
  match self {
    AddressSource | VlanPriority => 1
    VlanId => 2
    Address | SubnetMask | DefaultGatewayAddress | BackupGatewayAddress => 4
    MacAddress | DefaultGatewayMac | BackupGatewayMac => 6
  }
}

///|
#derive(Eq, @debug.Debug)
pub struct LanIpv4Field {
  parameter : LanIpv4Parameter
  revision : Int32
  data : Bytes
  raw : Bytes
}

///|
pub fn Response::lan_ipv4_parameter(
  self : Response,
  parameter : LanIpv4Parameter,
) -> LanIpv4Field raise ProtocolError {
  let raw = command_data(self, "Get LAN Configuration Parameters")
  guard raw.length() >= parameter.data_size() + 1 else {
    raise invalid("LAN IPv4 parameter has an invalid response length")
  }
  {
    parameter,
    revision: raw[0].to_int(),
    data: slice(raw, 1, parameter.data_size() + 1),
    raw,
  }
}

///|
fn validate_lan_ipv4_channel(channel : Int32) -> Unit raise ProtocolError {
  guard channel >= 1 && channel <= 14 else {
    raise invalid("LAN IPv4 channel must be in 1..14")
  }
}

///|
fn lan_ipv4_request(channel : Int32, parameter : LanIpv4Parameter) -> Bytes {
  Bytes::from_array([byte(channel), parameter.selector(), 0, 0])
}

///|
/// Read one selected parameter, without medium discovery or configuration locks.
/// All nonzero completion codes are errors, including for VLAN parameters.
pub async fn Client::lan_ipv4_parameter(
  self : Client,
  parameter : LanIpv4Parameter,
  channel~ : Int32 = 14,
) -> LanIpv4Field {
  validate_lan_ipv4_channel(channel)
  self
  .exchange(12, 2, lan_ipv4_request(channel, parameter))
  .lan_ipv4_parameter(parameter)
}

///|
#derive(Eq, @debug.Debug)
pub struct LanVlan {
  enabled : Bool
  id : Int32
}

///|
#derive(Eq, @debug.Debug)
pub struct LanIpv4ParameterResult {
  parameter : LanIpv4Parameter
  completion_code : Int32
  field : LanIpv4Field?
  // Full response data, even for an ignored optional-parameter completion.
  raw : Bytes
}

///|
#derive(Eq, @debug.Debug)
pub struct LanIpv4Configuration {
  address_source : Int32
  address : Bytes
  subnet_mask : Bytes
  mac_address : Bytes
  default_gateway_address : Bytes
  default_gateway_mac : Bytes
  backup_gateway_address : Bytes
  backup_gateway_mac : Bytes
  vlan : LanVlan?
  vlan_priority : Int32?
  parameters : Array[LanIpv4ParameterResult]
}

///|
/// Selected address/gateway/VLAN reads, not a complete `lan print` operation.
/// Match its two medium checks and selected-parameter order. Only VLAN ID and
/// priority completion failures are retained as absent fields; malformed success
/// responses still fail. There is no lock, commit or atomic snapshot guarantee.
pub async fn Client::lan_ipv4_configuration(
  self : Client,
  channel : Int32,
  timeout_ms~ : Int32 = 10000,
) -> LanIpv4Configuration {
  validate_lan_ipv4_channel(channel)
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    for _ in 0..<2 {
      let info = self
        .exchange(6, 0x42, Bytes::from_array([byte(channel)]))
        .channel_info()
      guard info.medium == 4 || info.medium == 6 else {
        raise invalid("selected channel is not a LAN channel")
      }
    }
    let required : Array[LanIpv4Field] = []
    let parameters : Array[LanIpv4ParameterResult] = []
    let mut vlan : LanVlan? = None
    let mut vlan_priority : Int32? = None
    for
      parameter in [
        LanIpv4Parameter::AddressSource,
        Address,
        SubnetMask,
        MacAddress,
        DefaultGatewayAddress,
        DefaultGatewayMac,
        BackupGatewayAddress,
        BackupGatewayMac,
        VlanId,
        VlanPriority,
      ] {
      let response = self.exchange(12, 2, lan_ipv4_request(channel, parameter))
      let field = if (parameter == VlanId || parameter == VlanPriority) &&
        response.completion_code != 0 {
        None
      } else {
        Some(response.lan_ipv4_parameter(parameter))
      }
      parameters.push({
        parameter,
        completion_code: response.completion_code,
        field,
        raw: response.data,
      })
      if field is Some(f) {
        match parameter {
          VlanId =>
            vlan = Some({
              enabled: (f.data[1].to_int() & 128) != 0,
              id: u16(f.data, 0) & 4095,
            })
          VlanPriority => vlan_priority = Some(f.data[0].to_int() & 7)
          _ => required.push(f)
        }
      }
    }
    {
      address_source: required[0].data[0].to_int() & 15,
      address: required[1].data,
      subnet_mask: required[2].data,
      mac_address: required[3].data,
      default_gateway_address: required[4].data,
      default_gateway_mac: required[5].data,
      backup_gateway_address: required[6].data,
      backup_gateway_mac: required[7].data,
      vlan,
      vlan_priority,
      parameters,
    }
  })
}

///|
pub extend LanIpv4Parameter with Eq::{equal, not_equal}

///|
pub extend LanIpv4Parameter with @debug.Debug::{to_repr}

///|
pub extend LanIpv4Field with Eq::{equal, not_equal}

///|
pub extend LanIpv4Field with @debug.Debug::{to_repr}

///|
pub extend LanVlan with Eq::{equal, not_equal}

///|
pub extend LanVlan with @debug.Debug::{to_repr}

///|
pub extend LanIpv4ParameterResult with Eq::{equal, not_equal}

///|
pub extend LanIpv4ParameterResult with @debug.Debug::{to_repr}

///|
pub extend LanIpv4Configuration with Eq::{equal, not_equal}

///|
pub extend LanIpv4Configuration with @debug.Debug::{to_repr}
