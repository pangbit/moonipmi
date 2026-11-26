///|
/// Previously reported power events in a saved Get Chassis Status reply.
#derive(Eq, @debug.Debug)
pub(all) enum SavedChassisPowerEvent {
  AcFailed
  OverloadShutdown
  FaultShutdown
  OtherReported
}

///|
pub extend SavedChassisPowerEvent with Eq::{equal, not_equal}

///|
pub extend SavedChassisPowerEvent with @debug.Debug::{to_repr}

///|
/// Power when captured, last-event flags and the reported two-bit restore policy.
pub struct SavedChassisPowerStatus {
  power_on : Bool
  last_power_events : Array[SavedChassisPowerEvent]
  restore_policy : Int32
}

///|
fn saved_chassis_response(
  reply : Bytes,
  command : Byte,
  name : String,
  max_size~ : Int32,
) -> Response raise ProtocolError {
  guard reply.length() >= 3 && reply.length() <= max_size &&
    reply[0] == 0x04 && reply[1] == command else {
    raise invalid("expected a saved direct LUN-0 \{name} reply")
  }
  { completion_code: reply[2].to_int(), data: slice(reply, 3, reply.length()) }
}

///|
/// Decode one saved direct LUN-0 Get System Restart Cause reply (§28.11).
pub fn decode_saved_restart_cause(reply : Bytes) -> RestartCause raise ProtocolError {
  saved_chassis_response(reply, 0x07, "Get System Restart Cause", max_size=5).restart_cause()
}

///|
/// Decode the reported unit and cumulative count from a saved §28.14 reply.
pub fn decode_saved_poh_counter(reply : Bytes) -> PowerOnHours raise ProtocolError {
  saved_chassis_response(reply, 0x0f, "Get POH Counter", max_size=8).power_on_hours()
}

///|
/// Read the power fields of one saved direct LUN-0 §28.2 reply.
pub fn decode_saved_chassis_power_status(reply : Bytes) -> SavedChassisPowerStatus raise ProtocolError {
  let status = saved_chassis_response(reply, 0x01, "Get Chassis Status", max_size=7).chassis_status()
  let events : Array[SavedChassisPowerEvent] = []
  let flags = status.last_power_event
  if (flags & 0x01) != 0 { events.push(AcFailed) }
  if (flags & 0x02) != 0 { events.push(OverloadShutdown) }
  if (flags & 0x08) != 0 { events.push(FaultShutdown) }
  // Group the remaining defined last-event flags. Bits 7:5 are reserved.
  if (flags & 0x14) != 0 { events.push(OtherReported) }
  { power_on: status.power_on, last_power_events: events, restore_policy: status.restore_policy }
}
