///|
/// A logical FRU ID and a physical device address are distinct namespaces.
#derive(Eq, @debug.Debug)
pub(all) enum FruLocatorDevice {
  LogicalId(Byte)
  PhysicalAddress(Byte)
}

///|
pub extend FruLocatorDevice with Eq::{equal, not_equal}

///|
pub extend FruLocatorDevice with @debug.Debug::{to_repr}

///|
/// Stored SDR type 0x11 metadata (§43.8). Addresses do not direct any request.
#derive(Eq, @debug.Debug)
pub struct SdrFruLocator {
  access_address : Byte
  device : FruLocatorDevice
  access_lun : Int32
  private_bus : Int32
  channel_byte : Byte
  routing_extension : Byte
  device_type : Byte
  device_modifier : Byte
  entity_id : Int32
  entity_instance : Int32
  logical_entity : Bool
  oem : Byte
  id_type_length : Byte
  raw_name : Bytes
  name : String?
}

///|
pub extend SdrFruLocator with Eq::{equal, not_equal}

///|
pub extend SdrFruLocator with @debug.Debug::{to_repr}

///|
fn sdr_stored_id(
  data : Bytes,
  id_at : Int32,
  label : String,
) -> (Byte, Bytes, String?) raise ProtocolError {
  guard data.length() > id_at && data.length() <= id_at + 17 else {
    raise invalid("invalid SDR \{label} body length")
  }
  let code = data[id_at]
  let length = code.to_int() & 0x1f
  let raw_name = slice(data, id_at + 1, data.length())
  let ascii = code >> 6 == 3
  guard length != 31 && (length == 0) == raw_name.is_empty() &&
    (!ascii || (length != 1 && length == raw_name.length())) else {
    raise invalid("invalid SDR \{label} ID length")
  }
  let name = if ascii && !raw_name.is_empty() &&
    raw_name.to_array().all(b => b >= 0x20 && b <= 0x7e) {
    Some(String::from_array(raw_name.to_array().map(b => b.to_int().unsafe_to_char())))
  } else {
    None
  }
  (code, raw_name, name)
}

///|
fn sdr_locator_name(
  data : Bytes,
  label : String,
) -> (Byte, Bytes, String?) raise ProtocolError {
  sdr_stored_id(data, 10, label)
}

///|
pub fn SdrRecord::fru_locator(self : SdrRecord) -> SdrFruLocator? raise ProtocolError {
  guard self.record_type == 0x11 else { return None }
  let data = self.data
  let (code, raw_name, name) = sdr_locator_name(data, "FRU device locator")
  Some({
    access_address: data[0],
    device: if (data[2] & 0x80) != 0 { LogicalId(data[1]) } else { PhysicalAddress(data[1]) },
    access_lun: (data[2].to_int() >> 3) & 3,
    private_bus: data[2].to_int() & 7,
    channel_byte: data[3],
    routing_extension: data[4],
    device_type: data[5],
    device_modifier: data[6],
    entity_id: data[7].to_int(),
    entity_instance: data[8].to_int() & 0x7f,
    logical_entity: (data[8] & 0x80) != 0,
    oem: data[9],
    id_type_length: code,
    raw_name,
    name,
  })
}

///|
/// Channel field recorded in byte 9 of a type 0x11 SDR (IPMI E7 Table 43-7).
pub fn SdrFruLocator::channel(self : SdrFruLocator) -> Int32 {
  (self.channel_byte >> 4).to_int()
}

///|
/// A stored direct logical FRU ID within this client's standard local subset.
/// This is not proof of presence, ownership or permission. Never follows routes.
pub fn SdrFruLocator::local_standard_id(self : SdrFruLocator) -> Byte? {
  guard self.access_address == 0x20 &&
    self.access_lun == 0 &&
    self.private_bus == 0 &&
    self.channel_byte == 0 &&
    self.routing_extension == 0 &&
    self.device_type == 0x10 &&
    (self.device_modifier == 0 || self.device_modifier == 2) else {
    return None
  }
  match self.device {
    LogicalId(id) if id != 0xff => Some(id)
    _ => None
  }
}

///|
/// One contributing record, including its source ID and original locator fields.
#derive(Eq, @debug.Debug)
pub struct SdrLocalFruLocatorSource {
  record_id : Int32
  locator : SdrFruLocator
}

///|
pub extend SdrLocalFruLocatorSource with Eq::{equal, not_equal}

///|
pub extend SdrLocalFruLocatorSource with @debug.Debug::{to_repr}

///|
/// Locator aliases for one advertised local FRU ID in one capture.
#derive(Eq, @debug.Debug)
pub struct SdrLocalFruLocatorGroup {
  id : Byte
  sources : Array[SdrLocalFruLocatorSource]
}

///|
pub extend SdrLocalFruLocatorGroup with Eq::{equal, not_equal}

///|
pub extend SdrLocalFruLocatorGroup with @debug.Debug::{to_repr}

///|
/// Group strict direct logical locators from a single controller snapshot.
/// Keep first-seen ID order and all contributing records, including repeats.
/// Callers must not combine captures or controllers. Grouping is not an
/// assertion of physical identity, presence or equivalence of entity fields.
pub fn group_local_fru_locators(
  records : ArrayView[SdrRecord],
) -> Array[SdrLocalFruLocatorGroup] raise ProtocolError {
  let groups : Array[SdrLocalFruLocatorGroup] = []
  let positions : Map[Byte, Int32] = Map([])
  for record in records {
    guard record.fru_locator() is Some(locator) &&
      locator.local_standard_id() is Some(id) else {
      continue
    }
    let source : SdrLocalFruLocatorSource = { record_id: record.record_id, locator, }
    match positions.get(id) {
      Some(index) => groups[index].sources.push(source)
      None => {
        positions[id] = groups.length()
        groups.push({ id, sources: [source] })
      }
    }
  }
  groups
}
