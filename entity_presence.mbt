///|
/// What an already obtained presence reading actually reports. A failed or
/// ambiguous reading is not evidence of an empty position.
#derive(Eq, @debug.Debug)
pub(all) enum EntityPresence {
  Present
  Absent
  EntityDisabled
  ReadingUnavailable
  ScanningDisabled
  NoStatus
  NoAssertedState
  ConflictingStates(Int32)
  UnrecognizedMask(Int32)
}

///|
pub extend EntityPresence with Eq::{equal, not_equal}

///|
pub extend EntityPresence with @debug.Debug::{to_repr}

///|
fn supports_entity_presence(sensor : SdrSensor) -> Bool {
  sensor.event_type == 0x08 ||
  (sensor.event_type == 0x6f && sensor.sensor_type == 0x25)
}

///|
/// Classify a captured reading for generic Availability type 0x08 or for
/// the sensor-specific Entity Presence layout (0x25/0x6F). An ordinary
/// enabled/disabled sensor (0x09) is not necessarily presence evidence.
pub fn SdrSensor::entity_presence(
  self : SdrSensor,
  reading : SensorReading,
) -> EntityPresence? {
  let specific = self.event_type == 0x6f && self.sensor_type == 0x25
  guard supports_entity_presence(self) else { return None }
  let allowed = if specific { 7 } else { 3 }
  match self.state(reading) {
    Unavailable => Some(ReadingUnavailable)
    ScanningDisabled => Some(ScanningDisabled)
    MissingStatus => Some(NoStatus)
    Discrete(0) => Some(NoAssertedState)
    Discrete(mask) if (mask & allowed) != mask => Some(UnrecognizedMask(mask))
    Discrete(1) => Some(if specific { Present } else { Absent })
    Discrete(2) => Some(if specific { Absent } else { Present })
    Discrete(4) => Some(EntityDisabled)
    Discrete(mask) => Some(ConflictingStates(mask))
    Threshold(_) => None
  }
}
