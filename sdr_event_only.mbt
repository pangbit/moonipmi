///|
/// An Event-Only sensor's recorded owner. Both variants expose a 7-bit ID.
#derive(Eq, @debug.Debug)
pub(all) enum SdrEventOwner {
  IpmbAddress(Byte)
  SoftwareId(Byte)
}

///|
pub extend SdrEventOwner with Eq::{equal, not_equal}

///|
pub extend SdrEventOwner with @debug.Debug::{to_repr}

///|
/// Stored type 0x03 metadata (§43.3), with no supported measurement implied.
#derive(Eq, @debug.Debug)
pub struct SdrEventOnlySensor {
  owner : SdrEventOwner
  owner_byte : Byte
  channel_lun_byte : Byte
  number : Byte
  entity_id : Byte
  entity_instance : Byte
  sensor_type : Byte
  event_type : Byte
  share_and_direction : Byte
  share_modifier : Byte
  oem : Byte
  id_type_length : Byte
  raw_name : Bytes
  name : String?
}

///|
pub extend SdrEventOnlySensor with Eq::{equal, not_equal}

///|
pub extend SdrEventOnlySensor with @debug.Debug::{to_repr}

///|
pub fn SdrRecord::event_only_sensor(self : SdrRecord) -> SdrEventOnlySensor? raise ProtocolError {
  guard self.record_type == 0x03 else { return None }
  let data = self.data
  let (code, raw_name, name) = sdr_stored_id(data, 11, "Event-Only sensor")
  guard data[2] != 0xff else { raise invalid("reserved Event-Only sensor number") }
  let owner_id = data[0] >> 1
  Some({
    owner: if (data[0] & 1) != 0 { SoftwareId(owner_id) } else { IpmbAddress(owner_id) },
    owner_byte: data[0],
    channel_lun_byte: data[1],
    number: data[2],
    entity_id: data[3],
    entity_instance: data[4],
    sensor_type: data[5],
    event_type: data[6],
    share_and_direction: data[7],
    share_modifier: data[8],
    oem: data[10],
    id_type_length: code,
    raw_name,
    name,
  })
}

///|
pub fn SdrEventOnlySensor::channel(self : SdrEventOnlySensor) -> Int32 {
  self.channel_lun_byte.to_int() >> 4
}

///|
pub fn SdrEventOnlySensor::sensor_lun(self : SdrEventOnlySensor) -> Int32 {
  self.channel_lun_byte.to_int() & 3
}

///|
pub fn SdrEventOnlySensor::fru_owner_lun(self : SdrEventOnlySensor) -> Int32 {
  (self.channel_lun_byte.to_int() >> 2) & 3
}

///|
/// The raw share-count field; it does not enumerate sensors or derive names.
pub fn SdrEventOnlySensor::share_count_field(self : SdrEventOnlySensor) -> Int32 {
  self.share_and_direction.to_int() & 15
}
