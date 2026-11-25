///|
/// Get Chassis Capabilities. Addresses are retained as reported, never followed.
#derive(Eq, @debug.Debug)
pub struct ChassisCapabilities {
  flags : Int32
  fru_address : Int32
  sdr_address : Int32
  sel_address : Int32
  system_management_address : Int32
  bridge_address : Int32?
}

///|
pub extend ChassisCapabilities with Eq::{equal, not_equal}

///|
pub extend ChassisCapabilities with @debug.Debug::{to_repr}

///|
pub fn Response::chassis_capabilities(
  self : Response,
) -> ChassisCapabilities raise ProtocolError {
  let d = command_data(self, "Get Chassis Capabilities")
  guard d.length() == 5 || d.length() == 6 else {
    raise invalid("Chassis Capabilities must contain 5 or 6 bytes")
  }
  {
    flags: d[0].to_int(),
    fru_address: d[1].to_int(),
    sdr_address: d[2].to_int(),
    sel_address: d[3].to_int(),
    system_management_address: d[4].to_int(),
    bridge_address: if d.length() == 6 {
      Some(d[5].to_int())
    } else {
      None
    },
  }
}

///|
#derive(Eq, @debug.Debug)
pub struct RestartCause {
  cause : Int32
  channel : Int32
}

///|
pub extend RestartCause with Eq::{equal, not_equal}

///|
pub extend RestartCause with @debug.Debug::{to_repr}

///|
pub fn Response::restart_cause(
  self : Response,
) -> RestartCause raise ProtocolError {
  let d = command_data(self, "Get System Restart Cause")
  guard d.length() == 2 else {
    raise invalid("Restart Cause must contain 2 bytes")
  }
  { cause: d[0].to_int() & 15, channel: d[1].to_int() & 15, }
}

///|
/// Unknown and OEM-defined causes remain numeric rather than guessed.
pub fn RestartCause::description(self : RestartCause) -> String? {
  restart_cause_description(self.cause)
}

///|
fn restart_cause_description(cause : Int32) -> String? {
  match cause {
    0 => Some("unknown")
    1 => Some("chassis power control command")
    2 => Some("reset via pushbutton")
    3 => Some("power-up via pushbutton")
    4 => Some("watchdog expired")
    5 => Some("OEM")
    6 => Some("power-up due to always-restore power policy")
    7 => Some("power-up due to restore-previous power policy")
    8 => Some("reset via PEF")
    9 => Some("power-cycle via PEF")
    10 => Some("soft reset")
    11 => Some("power-up via RTC wakeup")
    _ => None
  }
}

///|
pub async fn Client::chassis_capabilities(self : Client) -> ChassisCapabilities {
  self.exchange(0, 0, b"").chassis_capabilities()
}

///|
pub async fn Client::restart_cause(self : Client) -> RestartCause {
  self.exchange(0, 7, b"").restart_cause()
}

///|
/// Supported power-restore policies, not the currently configured policy.
/// `raw` retains reserved bits and any additional response bytes.
#derive(Eq, @debug.Debug)
pub struct PowerRestorePolicies {
  always_off : Bool
  previous : Bool
  always_on : Bool
  raw : Bytes
}

///|
pub extend PowerRestorePolicies with Eq::{equal, not_equal}

///|
pub extend PowerRestorePolicies with @debug.Debug::{to_repr}

///|
/// Decode the support bitmap returned by the NO_CHANGE policy query.
///
/// ```mbt check
/// test {
///   let response = @moonipmi.decode_response(
///     b"\x81\x04\x7b\x20\x00\x06\x00\x07\xd3", 0, 6, 0,
///   )
///   assert_eq(response.power_restore_policies().always_on, true)
/// }
/// ```
pub fn Response::power_restore_policies(
  self : Response,
) -> PowerRestorePolicies raise ProtocolError {
  let raw = command_data(self, "Power Restore Policy")
  guard raw.length() >= 1 else {
    raise invalid("Power Restore Policy must contain at least 1 byte")
  }
  let flags = raw[0].to_int()
  {
    always_off: (flags & 1) != 0,
    previous: (flags & 2) != 0,
    always_on: (flags & 4) != 0,
    raw,
  }
}

///|
/// Query supported policies using Set Power Restore Policy with NO_CHANGE (3),
/// as in ipmitool `chassis policy list`. Never selects or changes a policy.
pub async fn Client::power_restore_policies(
  self : Client,
) -> PowerRestorePolicies {
  self.exchange(0, 6, b"\x03").power_restore_policies()
}

///|
/// Chassis Power Control (`00/02`) actions. These commands change device state.
#derive(Eq, @debug.Debug)
pub(all) enum PowerControlAction {
  PowerDown
  PowerUp
  PowerCycle
  HardReset
  PulseDiag
  AcpiSoft
}

///|
pub fn PowerControlAction::selector(self : PowerControlAction) -> Byte {
  match self {
    PowerDown => 0
    PowerUp => 1
    PowerCycle => 2
    HardReset => 3
    PulseDiag => 4
    AcpiSoft => 5
  }
}

///|
/// Execute one explicitly selected Chassis Power Control action. The response
/// retains the completion code. No retry or privilege elevation is performed.
///
/// ```mbt nocheck
/// let response = client.power_control(PowerUp)
/// ```
pub async fn Client::power_control(
  self : Client,
  action : PowerControlAction,
) -> Response {
  self.exchange(0, 2, Bytes::from_array([action.selector()]))
}

///|
pub extend PowerControlAction with Eq::{equal, not_equal}

///|
pub extend PowerControlAction with @debug.Debug::{to_repr}

///|
/// Chassis Identify (`00/04`) request variants.
#derive(Eq, @debug.Debug)
pub(all) enum IdentifyRequest {
  Default
  Interval(Byte)
  Force
}

///|
/// Execute one Chassis Identify request. The response retains the completion code.
///
/// ```mbt nocheck
/// let response = client.identify(Interval(10))
/// ```
pub async fn Client::identify(
  self : Client,
  request : IdentifyRequest,
) -> Response {
  let data = match request {
    Default => b""
    Interval(value) => Bytes::from_array([value])
    Force => b"\x00\x01"
  }
  self.exchange(0, 4, data)
}

///|
pub extend IdentifyRequest with Eq::{equal, not_equal}

///|
pub extend IdentifyRequest with @debug.Debug::{to_repr}

///|
/// Get Power-On Hours Counter. Preserve the reported unit, including zero.
#derive(Eq, @debug.Debug)
pub struct PowerOnHours {
  minutes_per_count : Int32
  count : UInt32
}

///|
/// Exact product without ipmitool 1.8.19's single-precision display rounding.
pub fn PowerOnHours::total_minutes(self : PowerOnHours) -> UInt64 {
  self.count.to_uint64() * self.minutes_per_count.to_uint64()
}

///|
pub fn Response::power_on_hours(
  self : Response,
) -> PowerOnHours raise ProtocolError {
  let d = command_data(self, "Get Power-On Hours Counter")
  guard d.length() == 5 else {
    raise invalid("Power-On Hours Counter must contain 5 bytes")
  }
  { minutes_per_count: d[0].to_int(), count: u32(d, 1), }
}

///|
/// Read the Get Power-On Hours Counter response without interpreting it.
///
/// ```mbt nocheck
/// let response = client.power_on_hours_response()
/// ```
pub async fn Client::power_on_hours_response(self : Client) -> Response {
  self.exchange(0, 0x0f, b"")
}

///|
pub async fn Client::power_on_hours(self : Client) -> PowerOnHours {
  self.power_on_hours_response().power_on_hours()
}

///|
pub extend PowerOnHours with Eq::{equal, not_equal}

///|
pub extend PowerOnHours with @debug.Debug::{to_repr}
