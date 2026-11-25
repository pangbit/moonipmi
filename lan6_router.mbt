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
