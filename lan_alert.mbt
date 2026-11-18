///|
/// Number of Destinations advertises the last selector, not a list length.
/// Selector zero is always included by ipmitool 1.8.19 `lan alert print`.
#derive(Eq, @debug.Debug)
pub struct LanAlertCount {
  maximum_destination : Int32
  revision : Int32
  raw : Bytes
}

///|
/// ```mbt check
/// test {
///   let response = @moonipmi.decode_response(
///     b"\x81\x34\x4b\x20\x00\x02\x00\x11\x02\xcb", 12, 2, 0,
///   )
///   assert_eq(response.lan_alert_count().maximum_destination, 2)
/// }
/// ```
pub fn Response::lan_alert_count(
  self : Response,
) -> LanAlertCount raise ProtocolError {
  let raw = command_data(self, "Get LAN Alert Destination Count")
  guard raw.length() >= 2 else {
    raise invalid("LAN alert destination count has an invalid response length")
  }
  { maximum_destination: raw[1].to_int() & 15, revision: raw[0].to_int(), raw, }
}

///|
#derive(Eq, @debug.Debug)
pub struct LanAlertType {
  destination : Int32
  acknowledged : Bool
  kind : Int32
  // Acknowledge timeout when acknowledged, retry interval otherwise.
  timeout_seconds : Int32
  retries : Int32
  revision : Int32
  raw : Bytes
}

///|
pub fn LanAlertType::kind_description(self : LanAlertType) -> String {
  match self.kind {
    0 => "PET Trap"
    6 => "OEM 1"
    7 => "OEM 2"
    _ => "Unknown"
  }
}

///|
pub fn Response::lan_alert_type(
  self : Response,
) -> LanAlertType raise ProtocolError {
  let raw = command_data(self, "Get LAN Alert Destination Type")
  guard raw.length() >= 5 else {
    raise invalid("LAN alert destination type has an invalid response length")
  }
  {
    destination: raw[1].to_int(),
    acknowledged: (raw[2].to_int() & 128) != 0,
    kind: raw[2].to_int() & 7,
    timeout_seconds: raw[3].to_int(),
    retries: raw[4].to_int() & 7,
    revision: raw[0].to_int(),
    raw,
  }
}

///|
#derive(Eq, @debug.Debug)
pub struct LanAlertIpv4 {
  backup_gateway : Bool
  address : Bytes
  mac_address : Bytes
}

///|
#derive(Eq, @debug.Debug)
pub struct LanAlertAddress {
  destination : Int32
  format : Int32
  ipv4 : LanAlertIpv4?
  revision : Int32
  raw : Bytes
}

///|
/// Unknown address formats remain raw, as reference print omits their address.
pub fn Response::lan_alert_address(
  self : Response,
) -> LanAlertAddress raise ProtocolError {
  let raw = command_data(self, "Get LAN Alert Destination Address")
  guard raw.length() >= 14 else {
    raise invalid(
      "LAN alert destination address has an invalid response length",
    )
  }
  let format = raw[2].to_int() >> 4
  {
    destination: raw[1].to_int(),
    format,
    ipv4: if format == 0 {
      Some({
        backup_gateway: (raw[3].to_int() & 1) != 0,
        address: slice(raw, 4, 8),
        mac_address: slice(raw, 8, 14),
      })
    } else {
      None
    },
    revision: raw[0].to_int(),
    raw,
  }
}

///|
#derive(Eq, @debug.Debug)
pub struct LanAlertDestination {
  selector : Int32
  destination_type : LanAlertType
  address : LanAlertAddress
}

///|
/// Enumeration retains failed/short responses and continues to the next selector,
/// like reference print-all. Address is not read when the type read fails.
#derive(Eq, @debug.Debug)
pub struct LanAlertRead {
  selector : Int32
  type_response : Response
  address_response : Response?
}

///|
/// Decode a successful entry. Failed or incomplete entries raise ProtocolError;
/// their original responses remain available on the entry.
pub fn LanAlertRead::configuration(
  self : LanAlertRead,
) -> LanAlertDestination raise ProtocolError {
  let destination_type = self.type_response.lan_alert_type()
  guard self.address_response is Some(response) else {
    raise invalid("LAN alert destination address was not read")
  }
  {
    selector: self.selector,
    destination_type,
    address: response.lan_alert_address(),
  }
}

///|
#derive(Eq, @debug.Debug)
pub struct LanAlerts {
  count : LanAlertCount
  destinations : Array[LanAlertRead]
}

///|
fn validate_lan_alert_channel(channel : Int32) -> Unit raise ProtocolError {
  guard channel >= 1 && channel <= 14 else {
    raise invalid("LAN alert channel must be in 1..14")
  }
}

///|
async fn Client::lan_alert_preflight(self : Client, channel : Int32) -> Unit {
  let info = self
    .exchange(6, 0x42, Bytes::from_array([byte(channel)]))
    .channel_info()
  guard info.medium == 4 || info.medium == 6 else {
    raise invalid("selected channel is not a LAN channel")
  }
}

///|
async fn Client::read_lan_alert(
  self : Client,
  channel : Int32,
  selector : Int32,
) -> LanAlertRead {
  let type_response = self.exchange(
    12,
    2,
    Bytes::from_array([byte(channel), 18, byte(selector), 0]),
  )
  let address_response = if type_response.completion_code == 0 &&
    type_response.data.length() >= 5 {
    Some(
      self.exchange(
        12,
        2,
        Bytes::from_array([byte(channel), 19, byte(selector), 0]),
      ),
    )
  } else {
    None
  }
  { selector, type_response, address_response, }
}

///|
/// Read parameter 17 without channel discovery or a medium preflight.
pub async fn Client::lan_alert_count(
  self : Client,
  channel~ : Int32 = 14,
) -> LanAlertCount {
  validate_lan_alert_channel(channel)
  self
  .exchange(12, 2, Bytes::from_array([byte(channel), 17, 0, 0]))
  .lan_alert_count()
}

///|
/// Read one destination using one medium check, the advertised range, then
/// parameters 18 and 19. Selector zero is valid even when the count is zero.
pub async fn Client::lan_alert_destination(
  self : Client,
  channel : Int32,
  destination : Int32,
  timeout_ms~ : Int32 = 10000,
) -> LanAlertDestination {
  validate_lan_alert_channel(channel)
  guard destination >= 0 && destination <= 255 else {
    raise invalid("LAN alert destination must be in 0..255")
  }
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    self.lan_alert_preflight(channel)
    let count = self.lan_alert_count(channel~)
    guard destination <= count.maximum_destination else {
      raise invalid("LAN alert destination exceeds advertised range")
    }
    self.read_lan_alert(channel, destination).configuration()
  })
}

///|
/// Read selectors 0..maximum_destination inclusively, at most 16 destinations
/// and 34 commands. Entry completion/length failures are retained; exchange
/// failures and the overall deadline still abort the session. No partial CLI
/// output, automatic channel discovery, writes or atomic snapshot are provided.
pub async fn Client::lan_alerts(
  self : Client,
  channel : Int32,
  timeout_ms~ : Int32 = 10000,
) -> LanAlerts {
  validate_lan_alert_channel(channel)
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    self.lan_alert_preflight(channel)
    let count = self.lan_alert_count(channel~)
    let destinations : Array[LanAlertRead] = []
    for destination in 0..<=count.maximum_destination {
      destinations.push(self.read_lan_alert(channel, destination))
    }
    { count, destinations, }
  })
}

///|
pub extend LanAlertCount with Eq::{equal, not_equal}

///|
pub extend LanAlertCount with @debug.Debug::{to_repr}

///|
pub extend LanAlertType with Eq::{equal, not_equal}

///|
pub extend LanAlertType with @debug.Debug::{to_repr}

///|
pub extend LanAlertIpv4 with Eq::{equal, not_equal}

///|
pub extend LanAlertIpv4 with @debug.Debug::{to_repr}

///|
pub extend LanAlertAddress with Eq::{equal, not_equal}

///|
pub extend LanAlertAddress with @debug.Debug::{to_repr}

///|
pub extend LanAlertDestination with Eq::{equal, not_equal}

///|
pub extend LanAlertDestination with @debug.Debug::{to_repr}

///|
pub extend LanAlertRead with Eq::{equal, not_equal}

///|
pub extend LanAlertRead with @debug.Debug::{to_repr}

///|
pub extend LanAlerts with Eq::{equal, not_equal}

///|
pub extend LanAlerts with @debug.Debug::{to_repr}
