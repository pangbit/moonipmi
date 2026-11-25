///|
#derive(Eq, @debug.Debug)
pub(all) enum SdrOemManufacturer {
  ReportedOemManufacturer(Int32)
  UnspecifiedOemManufacturer
  UnrecognizedOemManufacturer
}

///|
pub extend SdrOemManufacturer with Eq::{equal, not_equal}

///|
pub extend SdrOemManufacturer with @debug.Debug::{to_repr}

///|
/// The standard C0h envelope. Vendor payload remains opaque.
#derive(Eq, @debug.Debug)
pub struct SdrOemEnvelope {
  manufacturer_raw : Bytes
  manufacturer : SdrOemManufacturer
  vendor_payload : Bytes
}

///|
pub extend SdrOemEnvelope with Eq::{equal, not_equal}

///|
pub extend SdrOemEnvelope with @debug.Debug::{to_repr}

///|
/// IPMI Table 43-11 reserves at most 64 bytes including the record header.
/// Unknown values do not turn into a vendor name or a device instruction.
pub fn SdrRecord::oem_envelope(self : SdrRecord) -> SdrOemEnvelope? raise ProtocolError {
  guard self.record_type == 0xc0 else { return None }
  let d = self.data
  guard d.length() >= 3 && d.length() <= 59 else {
    raise invalid("SDR OEM envelope body must contain 3..59 bytes")
  }
  let raw_value = u16(d, 0) | (d[2].to_int() << 16)
  let manufacturer = if raw_value == 0 {
    UnspecifiedOemManufacturer
  } else if raw_value >= 0xfffff {
    UnrecognizedOemManufacturer
  } else {
    ReportedOemManufacturer(raw_value)
  }
  Some({
    manufacturer_raw: slice(d, 0, 3),
    manufacturer,
    vendor_payload: slice(d, 3, d.length()),
  })
}
