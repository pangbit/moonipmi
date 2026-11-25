///|
/// Configured IPv6 router address sources reported by the addressed
/// controller, not active routes or reachability (IPMI Table 23-4, #64).
#derive(Eq, @debug.Debug)
pub struct Lan6RouterPolicy {
  revision : Byte
  flags_raw : Byte
}

///|
pub extend Lan6RouterPolicy with Eq::{equal, not_equal}

///|
pub extend Lan6RouterPolicy with @debug.Debug::{to_repr}

///|
pub fn Lan6RouterPolicy::static_enabled(self : Lan6RouterPolicy) -> Bool {
  (self.flags_raw & 1) != 0
}

///|
pub fn Lan6RouterPolicy::dynamic_enabled(self : Lan6RouterPolicy) -> Bool {
  (self.flags_raw & 2) != 0
}

///|
/// Reported Dynamic Router Info Set capacity (Table 23-4, #73). The raw
/// byte retains unsupported zero and the nonzero but below-minimum value 1.
#derive(Eq, @debug.Debug)
pub struct Lan6RouterSlots {
  revision : Byte
  capacity_raw : Byte
}

///|
pub extend Lan6RouterSlots with Eq::{equal, not_equal}

///|
pub extend Lan6RouterSlots with @debug.Debug::{to_repr}

///|
pub fn Response::lan6_router_policy(self : Response) -> Lan6RouterPolicy raise ProtocolError {
  let data = command_data(self, "Get IPv6 router address policy")
  guard data.length() == 2 else {
    raise invalid("IPv6 router address policy requires a revision and one data byte")
  }
  { revision: data[0], flags_raw: data[1] }
}

///|
pub fn Response::lan6_router_slots(self : Response) -> Lan6RouterSlots raise ProtocolError {
  let data = command_data(self, "Get IPv6 router info capacity")
  guard data.length() == 2 else {
    raise invalid("IPv6 router info capacity requires a revision and one data byte")
  }
  { revision: data[0], capacity_raw: data[1] }
}

///|
/// Read just parameter 64 on an explicit channel; do not look up a router.
pub async fn Client::lan6_router_policy(self : Client, channel : Int32) -> Lan6RouterPolicy {
  self.lan_parameter_response_for_selector(64, channel).lan6_router_policy()
}

///|
/// Read just parameter 73 on an explicit channel; do not enumerate info sets.
pub async fn Client::lan6_router_slots(self : Client, channel : Int32) -> Lan6RouterSlots {
  self.lan_parameter_response_for_selector(73, channel).lan6_router_slots()
}

///|
/// Prefix-length status for one explicit Dynamic Router Info Set (Table
/// 23-4, #76). FFh is unspecified; it does not mean a 255-bit prefix.
#derive(Eq, @debug.Debug)
pub struct Lan6RouterPrefixStatus {
  revision : Byte
  index : Byte
  length_raw : Byte
}

///|
pub extend Lan6RouterPrefixStatus with Eq::{equal, not_equal}

///|
pub extend Lan6RouterPrefixStatus with @debug.Debug::{to_repr}

///|
pub fn Lan6RouterPrefixStatus::prefix_length(self : Lan6RouterPrefixStatus) -> Int32? {
  if self.length_raw <= 128 { Some(self.length_raw.to_int()) } else { None }
}

///|
pub fn Lan6RouterPrefixStatus::unspecified(self : Lan6RouterPrefixStatus) -> Bool {
  self.length_raw == 0xff
}

///|
/// Most recently reported advertisement hop-limit byte (Table 23-4, #78).
/// It is not tied to any particular slot or an active local configuration.
#derive(Eq, @debug.Debug)
pub struct Lan6RouterHopLimit {
  revision : Byte
  hop_limit_raw : Byte
}

///|
pub extend Lan6RouterHopLimit with Eq::{equal, not_equal}

///|
pub extend Lan6RouterHopLimit with @debug.Debug::{to_repr}

///|
pub fn Lan6RouterHopLimit::advertised_limit(self : Lan6RouterHopLimit) -> Int32? {
  // RFC 4861 §4.2: a zero Cur Hop Limit is an unspecified advertisement.
  if self.hop_limit_raw == 0 { None } else { Some(self.hop_limit_raw.to_int()) }
}

///|
fn validate_lan6_router_index(index : Byte) -> Unit raise ProtocolError {
  // Parameter 73 can report at most 255 sets, indexed from zero.
  guard index != 0xff else { raise invalid("IPv6 router set index must be in 0..254") }
}

///|
pub fn Response::lan6_router_prefix_status(self : Response, expected_index : Byte) -> Lan6RouterPrefixStatus raise ProtocolError {
  validate_lan6_router_index(expected_index)
  let data = command_data(self, "Get IPv6 dynamic router prefix status")
  guard data.length() == 3 else {
    raise invalid("IPv6 router prefix status requires a revision, selector and one value")
  }
  guard data[1] == expected_index else { raise invalid("IPv6 router prefix selector does not match") }
  { revision: data[0], index: data[1], length_raw: data[2] }
}

///|
pub fn Response::lan6_router_hop_limit(self : Response) -> Lan6RouterHopLimit raise ProtocolError {
  let data = command_data(self, "Get IPv6 dynamic router advertised hop limit")
  guard data.length() == 2 else {
    raise invalid("IPv6 router advertised hop limit requires a revision and one data byte")
  }
  { revision: data[0], hop_limit_raw: data[1] }
}

///|
/// Read one specific prefix status without fetching any address or listing sets.
pub async fn Client::lan6_router_prefix_status(self : Client, channel : Int32, index : Byte) -> Lan6RouterPrefixStatus {
  validate_lan6_router_index(index)
  self.lan_parameter_response_for_selector(76, channel, set_selector=index).lan6_router_prefix_status(index)
}

///|
/// Read optional global advertisement metadata, not an indexed router setting.
pub async fn Client::lan6_router_hop_limit(self : Client, channel : Int32) -> Lan6RouterHopLimit {
  self.lan_parameter_response_for_selector(78, channel).lan6_router_hop_limit()
}
