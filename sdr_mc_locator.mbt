///|
/// Stored type 0x12 controller declarations (§43.9), not live capabilities.
#derive(Eq, @debug.Debug)
pub struct SdrMcLocator {
  address_byte : Byte
  channel_byte : Byte
  power_and_initialization_flags : Byte
  declared_capabilities : Byte
  entity_id : Byte?
  entity_instance : Byte
  oem : Byte
  id_type_length : Byte
  raw_name : Bytes
  name : String?
}

///|
pub extend SdrMcLocator with Eq::{equal, not_equal}

///|
pub extend SdrMcLocator with @debug.Debug::{to_repr}

///|
pub fn SdrRecord::mc_locator(self : SdrRecord) -> SdrMcLocator? raise ProtocolError {
  guard self.record_type == 0x12 else { return None }
  let data = self.data
  let (code, raw_name, name) = sdr_locator_name(data, "management controller locator")
  Some({
    address_byte: data[0],
    channel_byte: data[1],
    power_and_initialization_flags: data[2],
    declared_capabilities: data[3],
    entity_id: if data[7] == 0 { None } else { Some(data[7]) },
    entity_instance: data[8],
    oem: data[9],
    id_type_length: code,
    raw_name,
    name,
  })
}

///|
/// Names of the stored capability bits. "SDR access" can mean a central
/// repository or Device SDRs depending on the controller; do not infer a route.
pub fn SdrMcLocator::capability_names(self : SdrMcLocator) -> Array[String] {
  let labels = [
    "sensor device", "SDR access", "SEL device", "FRU inventory",
    "IPMB event receiver", "IPMB event generator", "bridge", "chassis device",
  ]
  [
    for bit in 0..<8
    if (self.declared_capabilities.to_int() & (1 << bit)) != 0 => labels[bit]
  ]
}
