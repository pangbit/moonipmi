///|
fn slot_event_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 Slot/Connector (0x21), not Drive Slot (0x0d).
  let labels = [
    "Slot fault reported",
    "Slot identify indication reported",
    "Device installed or attached to slot",
    "Slot ready for installation",
    "Slot ready for removal",
    "Slot power off reported",
    "Slot device removal requested",
    "Slot interlock asserted",
    "Slot disabled",
    "Slot holds a spare device",
  ]
  labels.get(offset)
}

///|
/// Independently tagged Slot/Connector fields from a saved event, not a
/// physical inventory or an address. A support decision is not inferred.
#derive(Eq, @debug.Debug)
pub struct SelSlotContext {
  slot_type_code : Byte?
  slot_number : Byte?
}

///|
pub extend SelSlotContext with Eq::{equal, not_equal}

///|
pub extend SelSlotContext with @debug.Debug::{to_repr}

///|
/// Preserve a nonzero reserved high bit in the raw type instead of masking it.
pub fn SelSlotContext::slot_type_label(self : SelSlotContext) -> String? {
  guard self.slot_type_code is Some(code) else { return None }
  let labels = [
    "PCI", "drive array", "external peripheral", "docking",
    "other internal expansion", "associated sensor entity", "AdvancedTCA",
    "DIMM or memory device", "fan", "PCI Express", "parallel SCSI", "SATA or SAS",
  ]
  labels.get(code.to_int())
}

///|
pub fn SelEvent::slot_context(self : SelEvent) -> SelSlotContext? {
  guard self.revision == 4 &&
    self.sensor_type == 0x21 &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 else {
    return None
  }
  let first = self.event_data[0]
  guard slot_event_description((first & 15).to_int()) is Some(_) else {
    return None
  }
  let slot_type_code = if (first & 0xc0) == 0xc0 {
    Some(self.event_data[1])
  } else {
    None
  }
  let slot_number = if (first & 0x30) == 0x30 {
    Some(self.event_data[2])
  } else {
    None
  }
  if slot_type_code is None && slot_number is None {
    None
  } else {
    Some({ slot_type_code, slot_number })
  }
}
