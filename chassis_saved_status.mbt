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
/// Read the power fields of one saved direct LUN-0 §28.2 reply.
pub fn decode_saved_chassis_power_status(reply : Bytes) -> SavedChassisPowerStatus raise ProtocolError {
  guard reply.length() >= 3 && reply.length() <= 7 &&
    reply[0] == 0x04 && reply[1] == 0x01 else {
    raise invalid("expected a saved direct LUN-0 Get Chassis Status reply")
  }
  let status = Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.chassis_status()
  let events : Array[SavedChassisPowerEvent] = []
  let flags = status.last_power_event
  if (flags & 0x01) != 0 { events.push(AcFailed) }
  if (flags & 0x02) != 0 { events.push(OverloadShutdown) }
  if (flags & 0x08) != 0 { events.push(FaultShutdown) }
  // Group the remaining defined last-event flags. Bits 7:5 are reserved.
  if (flags & 0x14) != 0 { events.push(OtherReported) }
  { power_on: status.power_on, last_power_events: events, restore_policy: status.restore_policy }
}
