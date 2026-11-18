///|
/// TTL and the original bit positions of the flags, precedence and ToS fields.
#derive(Eq, @debug.Debug)
pub struct LanIpv4Header {
  ttl : Int32
  flags : Int32
  precedence : Int32
  type_of_service : Int32
  field : LanParameterField
}

///|
pub fn LanParameterField::ipv4_header(
  self : LanParameterField,
) -> LanIpv4Header raise ProtocolError {
  guard self.parameter == IpHeader else {
    raise invalid("IPv4 header requires LAN parameter 7")
  }
  {
    ttl: self.data[0].to_int(),
    flags: self.data[1].to_int() & 0xe0,
    precedence: self.data[2].to_int() & 0xe0,
    type_of_service: self.data[2].to_int() & 0x1e,
    field: self,
  }
}

///|
/// Stored enables for BMC-generated ARP responses and gratuitous ARP.
#derive(Eq, @debug.Debug)
pub struct LanArpControl {
  arp_responses_enabled : Bool
  gratuitous_arp_enabled : Bool
  field : LanParameterField
}

///|
pub fn LanParameterField::arp_control(
  self : LanParameterField,
) -> LanArpControl raise ProtocolError {
  guard self.parameter == ArpControl else {
    raise invalid("ARP control requires LAN parameter 10")
  }
  let flags = self.data[0].to_int()
  {
    arp_responses_enabled: (flags & 2) != 0,
    gratuitous_arp_enabled: (flags & 1) != 0,
    field: self,
  }
}

///|
/// Configured interval in milliseconds with the original response field.
#derive(Eq, @debug.Debug)
pub struct LanGratuitousArpInterval {
  milliseconds : Int32
  field : LanParameterField
}

///|
pub fn LanParameterField::gratuitous_arp_interval(
  self : LanParameterField,
) -> LanGratuitousArpInterval raise ProtocolError {
  guard self.parameter == GratuitousArpInterval else {
    raise invalid("gratuitous ARP interval requires LAN parameter 11")
  }
  { milliseconds: (self.data[0].to_int() + 1) * 500, field: self, }
}

///|
/// Whole seconds used by ipmitool 1.8.19 before it formats the value as a decimal.
pub fn LanGratuitousArpInterval::ipmitool_print_seconds(
  self : LanGratuitousArpInterval,
) -> Int32 {
  self.milliseconds / 1000
}

///|
#derive(Eq, @debug.Debug)
pub struct LanIpv4HeaderAndArp {
  header : LanIpv4Header
  arp_control : LanArpControl
  gratuitous_arp_interval : LanGratuitousArpInterval
}

///|
/// Read parameters 7, 10 and 11 on the explicit channel with one deadline.
/// Each failed read stops the group, including an unsupported ARP parameter.
pub async fn Client::lan_ipv4_header_and_arp(
  self : Client,
  channel : Int32,
  timeout_ms~ : Int32 = 10000,
) -> LanIpv4HeaderAndArp {
  validate_lan_ipv4_channel(channel)
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    let header = self.lan_parameter(IpHeader, channel~).ipv4_header()
    let arp_control = self.lan_parameter(ArpControl, channel~).arp_control()
    let gratuitous_arp_interval = self
      .lan_parameter(GratuitousArpInterval, channel~)
      .gratuitous_arp_interval()
    { header, arp_control, gratuitous_arp_interval, }
  })
}

///|
pub extend LanIpv4Header with Eq::{equal, not_equal}

///|
pub extend LanIpv4Header with @debug.Debug::{to_repr}

///|
pub extend LanArpControl with Eq::{equal, not_equal}

///|
pub extend LanArpControl with @debug.Debug::{to_repr}

///|
pub extend LanGratuitousArpInterval with Eq::{equal, not_equal}

///|
pub extend LanGratuitousArpInterval with @debug.Debug::{to_repr}

///|
pub extend LanIpv4HeaderAndArp with Eq::{equal, not_equal}

///|
pub extend LanIpv4HeaderAndArp with @debug.Debug::{to_repr}
