///|
/// Stored Generic Device Locator data (§43.7). No route is followed and
/// no addresses are expanded from the span.
#derive(Eq, @debug.Debug)
pub struct SdrGenericLocator {
  access_address_byte : Byte
  device_address_byte : Byte
  channel_lun_bus_byte : Byte
  span_byte : Byte
  device_type : Byte
  device_modifier : Byte
  entity_id : Byte?
  entity_instance : Byte
  oem : Byte
  id_type_length : Byte
  raw_name : Bytes
  name : String?
}

///|
pub extend SdrGenericLocator with Eq::{equal, not_equal}

///|
pub extend SdrGenericLocator with @debug.Debug::{to_repr}

///|
pub fn SdrRecord::generic_locator(self : SdrRecord) -> SdrGenericLocator? raise ProtocolError {
  guard self.record_type == 0x10 else { return None }
  let data = self.data
  let (code, raw_name, name) = sdr_locator_name(data, "generic device locator")
  Some({
    access_address_byte: data[0],
    device_address_byte: data[1],
    channel_lun_bus_byte: data[2],
    span_byte: data[3],
    device_type: data[5],
    device_modifier: data[6],
    entity_id: if data[7] == 0 { None } else { Some(data[7]) },
    entity_instance: data[8],
    oem: data[9],
    id_type_length: code,
    raw_name,
    name,
  })
}

///|
pub fn SdrGenericLocator::slave_address_7bit(self : SdrGenericLocator) -> Byte {
  self.device_address_byte >> 1
}

///|
pub fn SdrGenericLocator::channel(self : SdrGenericLocator) -> Int32 {
  ((self.device_address_byte.to_int() & 1) << 3) |
  (self.channel_lun_bus_byte.to_int() >> 5)
}

///|
pub fn SdrGenericLocator::access_lun(self : SdrGenericLocator) -> Int32 {
  (self.channel_lun_bus_byte.to_int() >> 3) & 3
}

///|
pub fn SdrGenericLocator::private_bus_field(self : SdrGenericLocator) -> Int32 {
  self.channel_lun_bus_byte.to_int() & 7
}

///|
pub fn SdrGenericLocator::additional_addresses(self : SdrGenericLocator) -> Int32 {
  self.span_byte.to_int() & 7
}
