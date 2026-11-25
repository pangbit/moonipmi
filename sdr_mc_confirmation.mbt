///|
/// Type 0x13 explicitly distinguishes unspecified and ignored Product IDs.
#derive(Eq, @debug.Debug)
pub(all) enum SdrConfirmationProductId {
  Unspecified
  IgnoreForComparison
  ProductId(Int32)
}

///|
pub extend SdrConfirmationProductId with Eq::{equal, not_equal}

///|
pub extend SdrConfirmationProductId with @debug.Debug::{to_repr}

///|
/// A previously recorded controller identity (§43.10), not live identity proof.
#derive(Eq, @debug.Debug)
pub struct SdrMcConfirmation {
  address_byte : Byte
  channel : Int32
  device_id : Byte?
  device_revision : Int32
  firmware_major : Int32
  firmware_minor_bcd : Byte
  ipmi_version_bcd : Byte
  manufacturer_id : Int32?
  product_id : SdrConfirmationProductId
  raw_guid : Bytes?
}

///|
pub extend SdrMcConfirmation with Eq::{equal, not_equal}

///|
pub extend SdrMcConfirmation with @debug.Debug::{to_repr}

///|
pub fn SdrRecord::mc_confirmation(self : SdrRecord) -> SdrMcConfirmation? raise ProtocolError {
  guard self.record_type == 0x13 else { return None }
  let data = self.data
  guard data.length() == 27 else {
    raise invalid("SDR management controller confirmation must contain 27 bytes")
  }
  let manufacturer = u16(data, 6) | ((data[8].to_int() & 15) << 16)
  let product : SdrConfirmationProductId = match u16(data, 9) {
    0 => Unspecified
    0xffff => IgnoreForComparison
    id => ProductId(id)
  }
  let guid = slice(data, 11, 27)
  Some({
    address_byte: data[0],
    channel: data[2].to_int() >> 4,
    device_id: if data[1] == 0 { None } else { Some(data[1]) },
    device_revision: data[2].to_int() & 15,
    firmware_major: data[3].to_int() & 0x7f,
    firmware_minor_bcd: data[4],
    ipmi_version_bcd: data[5],
    manufacturer_id: if manufacturer == 0xfffff { None } else { Some(manufacturer) },
    product_id: product,
    raw_guid: if guid.iter().all(b => b == 0) { None } else { Some(guid) },
  })
}
