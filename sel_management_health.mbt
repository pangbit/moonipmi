///|
fn management_health_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 Management Subsystem Health (0x28).
  let labels = [
    "Sensor access degraded or unavailable",
    "Controller access degraded or unavailable",
    "Management controller intentionally offline",
    "Management controller unavailable due to an error",
    "Sensor failure reported",
    "FRU failure reported",
  ]
  labels.get(offset)
}

///|
/// A reported logical FRU number in the scope of the recorded IPMB generator.
#derive(Eq, @debug.Debug)
pub struct SelLogicalFruFailure {
  device_id : Byte
  lun : Byte
}

///|
pub extend SelLogicalFruFailure with Eq::{equal, not_equal}

///|
pub extend SelLogicalFruFailure with @debug.Debug::{to_repr}

///|
/// The stored address and access fields of a reported non-intelligent FRU.
/// A zero private-bus field alone does not identify the bus.
#derive(Eq, @debug.Debug)
pub struct SelPhysicalFruFailure {
  address_7bit : Byte
  lun : Byte
  private_bus_id : Byte
}

///|
pub extend SelPhysicalFruFailure with Eq::{equal, not_equal}

///|
pub extend SelPhysicalFruFailure with @debug.Debug::{to_repr}

///|
fn SelEvent::management_health_event_data(
  self : SelEvent,
) -> Bytes? {
  if self.revision == 4 &&
    self.sensor_type == 0x28 &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 {
    Some(self.event_data)
  } else {
    None
  }
}

///|
/// Report Event Data 2 as the affected sensor, distinct from the event source,
/// only when the event explicitly tags it as a standard, non-reserved number.
pub fn SelEvent::reported_affected_sensor_number(self : SelEvent) -> Byte? {
  guard self.management_health_event_data() is Some(data) else { return None }
  let offset = data[0] & 0x0f
  if (offset == 0 || offset == 4) && (data[0] & 0xc0) == 0xc0 && data[1] != 0xff {
    Some(data[1])
  } else {
    None
  }
}

///|
fn SelEvent::management_health_fru_data(self : SelEvent) -> Bytes? {
  guard self.management_health_event_data() is Some(data) &&
    data[0] == 0xf5 &&
    self.generator_source() is Some(IpmbGenerator(address_7bit=_, channel=_, lun=_)) else {
    return None
  }
  Some(data)
}

///|
/// Read a well-formed logical FRU failure extension with an IPMB generator.
pub fn SelEvent::reported_logical_fru_failure(
  self : SelEvent,
) -> SelLogicalFruFailure? {
  guard self.management_health_fru_data() is Some(data) else { return None }
  // Logical bit set, reserved and private-bus bits zero.
  if (data[1] & 0xe7) == 0x80 && data[2] != 0xff {
    Some({ device_id: data[2], lun: (data[1] >> 3) & 3 })
  } else {
    None
  }
}

///|
/// Read the physical FRU fields of a tagged report with an IPMB generator
/// (IPMI E7 Table 42-3). The fields carry no verified route or asset identity.
pub fn SelEvent::reported_physical_fru_failure(
  self : SelEvent,
) -> SelPhysicalFruFailure? {
  guard self.management_health_fru_data() is Some(data) &&
    (data[1] & 0xe0) == 0 && (data[2] & 1) == 0 else {
    return None
  }
  Some({
    address_7bit: data[2] >> 1,
    lun: (data[1] >> 3) & 3,
    private_bus_id: data[1] & 7,
  })
}
