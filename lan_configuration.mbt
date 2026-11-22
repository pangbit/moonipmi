///|
/// The parameters read by ipmitool 1.8.19 `lan print`, with zero set/block selectors.
#derive(Eq, @debug.Debug)
pub(all) enum LanParameter {
  SetInProgress
  AuthenticationSupport
  AuthenticationEnables
  AddressSource
  Address
  SubnetMask
  MacAddress
  SnmpCommunity
  IpHeader
  ArpControl
  GratuitousArpInterval
  DefaultGatewayAddress
  DefaultGatewayMac
  BackupGatewayAddress
  BackupGatewayMac
  VlanId
  VlanPriority
  CipherSuiteCount
  CipherSuites
  CipherPrivileges
  BadPasswordThreshold
}

///|
pub fn LanParameter::selector(self : LanParameter) -> Byte {
  match self {
    SetInProgress => 0
    AuthenticationSupport => 1
    AuthenticationEnables => 2
    Address => 3
    AddressSource => 4
    MacAddress => 5
    SubnetMask => 6
    IpHeader => 7
    ArpControl => 10
    GratuitousArpInterval => 11
    DefaultGatewayAddress => 12
    DefaultGatewayMac => 13
    BackupGatewayAddress => 14
    BackupGatewayMac => 15
    SnmpCommunity => 16
    VlanId => 20
    VlanPriority => 21
    CipherSuiteCount => 22
    CipherSuites => 23
    CipherPrivileges => 24
    BadPasswordThreshold => 26
  }
}

///|
fn LanParameter::minimum_size(self : LanParameter) -> Int32 {
  match self {
    SetInProgress
    | AuthenticationSupport
    | AddressSource
    | ArpControl
    | GratuitousArpInterval
    | VlanPriority
    | CipherSuiteCount
    | CipherSuites => 1
    VlanId => 2
    IpHeader => 3
    Address | SubnetMask | DefaultGatewayAddress | BackupGatewayAddress => 4
    AuthenticationEnables => 5
    MacAddress | DefaultGatewayMac | BackupGatewayMac | BadPasswordThreshold =>
      6
    CipherPrivileges => 9
    SnmpCommunity => 18
  }
}

///|
/// Complete parameter bytes, excluding only the revision byte. Cipher-suite
/// entries follow the reserved byte in `data`; this read does not negotiate them.
#derive(Eq, @debug.Debug)
pub struct LanParameterField {
  parameter : LanParameter
  revision : Int32
  data : Bytes
  raw : Bytes
}

///|
/// Require a complete known layout; retain any additional bytes verbatim.
///
/// ```mbt check
/// test {
///   let response = @moonipmi.decode_response(
///     b"\x81\x34\x4b\x20\x00\x02\x00\x11\x40\xa0\x5e\x8f", 12, 2, 0,
///   )
///   let field = response.lan_parameter(IpHeader)
///   assert_eq(field.revision, 0x11)
///   assert_eq(field.data, b"\x40\xa0\x5e")
/// }
/// ```
pub fn Response::lan_parameter(
  self : Response,
  parameter : LanParameter,
) -> LanParameterField raise ProtocolError {
  let raw = command_data(self, "Get LAN Configuration Parameters")
  guard raw.length() >= parameter.minimum_size() + 1 else {
    raise invalid("LAN parameter has an invalid response length")
  }
  {
    parameter,
    revision: raw[0].to_int(),
    data: slice(raw, 1, raw.length()),
    raw,
  }
}

///|
/// Read channel information for LAN operations on channels 1..14, including
/// the additional channel numbers accepted by the reference LAN entry points.
///
/// ```mbt nocheck
/// let info = client.lan_channel_info(14)
/// ```
pub async fn Client::lan_channel_info(
  self : Client,
  channel : Int32,
) -> ChannelInfo {
  self.lan_channel_info_response(channel).channel_info()
}

///|
/// Read Get Channel Info for a LAN operation on channels 1..14.
/// Returns the completion code and raw data for command-specific diagnostics.
///
/// ```mbt nocheck
/// let response = client.lan_channel_info_response(14)
/// ```
pub async fn Client::lan_channel_info_response(
  self : Client,
  channel : Int32,
) -> Response {
  validate_lan_ipv4_channel(channel)
  self.exchange(6, 0x42, Bytes::from_array([byte(channel)]))
}

///|
/// Read one named LAN parameter without interpreting its completion code.
/// This is a read-only transport operation for command-specific output policies.
///
/// ```mbt nocheck
/// let response = client.lan_parameter_response(IpHeader, channel=14)
/// ```
pub async fn Client::lan_parameter_response(
  self : Client,
  parameter : LanParameter,
  channel~ : Int32 = 14,
) -> Response {
  self.lan_parameter_response_for_selector(parameter.selector(), channel)
}

///|
/// Read the raw IPv6/IPv4 Support parameter (50) on an explicit channel 1..14.
/// The response retains the completion code and the revision-prefixed data.
///
/// ```mbt nocheck
/// let response = client.lan6_support_response(14)
/// ```
pub async fn Client::lan6_support_response(
  self : Client,
  channel : Int32,
) -> Response {
  self.lan_parameter_response_for_selector(50, channel)
}

///|
/// Read the raw IPv6/IPv4 Addressing Enables parameter (51) on channel 1..14.
/// The response retains the completion code and the revision-prefixed mode.
///
/// ```mbt nocheck
/// let response = client.lan6_enables_response(14)
/// ```
pub async fn Client::lan6_enables_response(
  self : Client,
  channel : Int32,
) -> Response {
  self.lan_parameter_response_for_selector(51, channel)
}

///|
/// Read the raw IPv6 Header Traffic Class parameter (52) on channel 1..14.
/// The response retains the completion code and revision-prefixed byte.
///
/// ```mbt nocheck
/// let response = client.lan6_traffic_class_response(14)
/// ```
pub async fn Client::lan6_traffic_class_response(
  self : Client,
  channel : Int32,
) -> Response {
  self.lan_parameter_response_for_selector(52, channel)
}

///|
/// Read the raw IPv6 Header Static Hop Limit parameter (53) on channel 1..14.
/// The response retains the completion code and revision-prefixed byte.
///
/// ```mbt nocheck
/// let response = client.lan6_static_hops_response(14)
/// ```
pub async fn Client::lan6_static_hops_response(
  self : Client,
  channel : Int32,
) -> Response {
  self.lan_parameter_response_for_selector(53, channel)
}

///|
/// Read the raw IPv6 Header Flow Label parameter (54) on channel 1..14.
/// The response retains the completion code and revision-prefixed data.
///
/// ```mbt nocheck
/// let response = client.lan6_flow_label_response(14)
/// ```
pub async fn Client::lan6_flow_label_response(
  self : Client,
  channel : Int32,
) -> Response {
  self.lan_parameter_response_for_selector(54, channel)
}

///|
/// Read the raw IPv6 Status parameter (55) on channel 1..14.
/// The response retains the completion code and the revision-prefixed data.
///
/// ```mbt nocheck
/// let response = client.lan6_status_response(14)
/// ```
pub async fn Client::lan6_status_response(
  self : Client,
  channel : Int32,
) -> Response {
  self.lan_parameter_response_for_selector(55, channel)
}

///|
/// Read one raw IPv6 Static Address record (parameter 56) on channel 1..14.
/// The index is the one-byte set selector. The response retains the completion
/// code and revision-prefixed record.
///
/// ```mbt nocheck
/// let response = client.lan6_static_address_response(14, 2)
/// ```
pub async fn Client::lan6_static_address_response(
  self : Client,
  channel : Int32,
  index : Byte,
) -> Response {
  self.lan_parameter_response_for_selector(56, channel, set_selector=index)
}

///|
/// Read one raw IPv6 Dynamic Address record (parameter 59) on channel 1..14.
/// The index is the one-byte set selector. The response retains the completion
/// code and revision-prefixed record.
///
/// ```mbt nocheck
/// let response = client.lan6_dynamic_address_response(14, 2)
/// ```
pub async fn Client::lan6_dynamic_address_response(
  self : Client,
  channel : Int32,
  index : Byte,
) -> Response {
  self.lan_parameter_response_for_selector(59, channel, set_selector=index)
}

///|
async fn Client::lan_parameter_response_for_selector(
  self : Client,
  selector : Byte,
  channel : Int32,
  set_selector~ : Byte = 0,
) -> Response {
  validate_lan_ipv4_channel(channel)
  self.exchange(
    12,
    2,
    Bytes::from_array([byte(channel), selector, set_selector, 0]),
  )
}

///|
/// Read one named LAN parameter on channel 1..14 without a medium preflight.
/// Every nonzero completion is an error. Authentication/session policy is unchanged.
pub async fn Client::lan_parameter(
  self : Client,
  parameter : LanParameter,
  channel~ : Int32 = 14,
) -> LanParameterField {
  self.lan_parameter_response(parameter, channel~).lan_parameter(parameter)
}

///|
#derive(Eq, @debug.Debug)
pub struct LanParameterResult {
  parameter : LanParameter
  completion_code : Int32
  field : LanParameterField?
  raw : Bytes
}

///|
/// Acquire all 21 parameters read by reference `lan print`, in its request order.
/// Two channel-medium checks precede the reads. Only VLAN ID/priority completion
/// failures are tolerated and retained. Success returns complete raw fields;
/// it does not implement CLI formatting, automatic discovery or an atomic snapshot.
pub async fn Client::lan_configuration(
  self : Client,
  channel : Int32,
  timeout_ms~ : Int32 = 10000,
) -> Array[LanParameterResult] {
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
    let parameters : Array[LanParameterResult] = []
    for
      parameter in [
        LanParameter::SetInProgress,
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
      ] {
      let response = self.exchange(
        12,
        2,
        Bytes::from_array([byte(channel), parameter.selector(), 0, 0]),
      )
      let field = if response.completion_code != 0 &&
        (parameter == VlanId || parameter == VlanPriority) {
        None
      } else {
        Some(response.lan_parameter(parameter))
      }
      parameters.push({
        parameter,
        completion_code: response.completion_code,
        field,
        raw: response.data,
      })
    }
    parameters
  })
}

///|
pub extend LanParameter with Eq::{equal, not_equal}

///|
pub extend LanParameter with @debug.Debug::{to_repr}

///|
pub extend LanParameterField with Eq::{equal, not_equal}

///|
pub extend LanParameterField with @debug.Debug::{to_repr}

///|
pub extend LanParameterResult with Eq::{equal, not_equal}

///|
pub extend LanParameterResult with @debug.Debug::{to_repr}
