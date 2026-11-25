///|
/// Recorded context of a failed chipset power-state request. Even equal
/// codes do not say the request succeeded or indicate current power.
#derive(Eq, @debug.Debug)
pub struct SelChipsetPowerFailure {
  requested_raw : Byte?
  at_request_raw : Byte?
}

///|
pub extend SelChipsetPowerFailure with Eq::{equal, not_equal}

///|
pub extend SelChipsetPowerFailure with @debug.Debug::{to_repr}

///|
pub fn SelChipsetPowerFailure::requested_label(self : SelChipsetPowerFailure) -> String? {
  guard self.requested_raw is Some(code) && code <= 0x0c else { return None }
  system_acpi_state_description(code.to_int())
}

///|
pub fn SelChipsetPowerFailure::at_request_label(self : SelChipsetPowerFailure) -> String? {
  guard self.at_request_raw is Some(code) && code <= 0x0d else { return None }
  // Table 42-3 uses 0Dh as unknown for the state at request time only.
  if code == 0x0d {
    Some("state at request reported as unknown")
  } else {
    system_acpi_state_description(code.to_int())
  }
}

///|
/// IPMI Table 42-3, Chip Set sensor type 19h, offset 00h only. Decode each
/// raw state only if Event Data 1 tags that particular field as standard.
pub fn SelEvent::chipset_power_failure(self : SelEvent) -> SelChipsetPowerFailure? {
  guard self.revision == 4 && self.sensor_type == 0x19 &&
    self.event_type == 0x6f && self.event_data.length() == 3 else {
    return None
  }
  let tag = self.event_data[0]
  guard (tag & 15) == 0 else { return None }
  let requested_raw = if (tag & 0xc0) == 0xc0 { Some(self.event_data[1]) } else { None }
  let at_request_raw = if (tag & 0x30) == 0x30 { Some(self.event_data[2]) } else { None }
  if requested_raw is None && at_request_raw is None {
    None
  } else {
    Some({ requested_raw, at_request_raw })
  }
}
