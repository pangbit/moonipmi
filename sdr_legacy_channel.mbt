///|
/// One channel byte in an IPMI 1.0 Message Channel Info SDR. It is not
/// current Get Channel Info and cannot be used as a route.
#derive(Eq, @debug.Debug)
pub struct LegacySdrChannel {
  index : Int32
  raw : Byte
}

///|
pub extend LegacySdrChannel with Eq::{equal, not_equal}

///|
pub extend LegacySdrChannel with @debug.Debug::{to_repr}

///|
pub fn LegacySdrChannel::protocol_label(self : LegacySdrChannel) -> String? {
  let protocol = self.raw & 15
  if self.index == 0 && protocol != 0 && self.raw != 0xa1 {
    return None
  }
  match protocol {
    0 => Some("not present")
    1 => Some("IPMB")
    2 => Some("ICMB 1.0")
    3 => Some("ICMB 0.9")
    4 => Some("SMBus 1.0 Host")
    5 => Some("System Format")
    0x0c | 0x0d | 0x0e | 0x0f => Some("OEM protocol (opaque)")
    _ => None
  }
}

///|
fn LegacySdrChannel::known_present(self : LegacySdrChannel) -> Bool {
  (self.raw & 15) != 0 && self.protocol_label() is Some(_)
}

///|
pub fn LegacySdrChannel::receive_lun(self : LegacySdrChannel) -> Byte? {
  let code = (self.raw >> 4) & 7
  if self.known_present() && code <= 3 { Some(code) } else { None }
}

///|
pub fn LegacySdrChannel::transmit_advertised(self : LegacySdrChannel) -> Bool? {
  if self.known_present() { Some((self.raw & 0x80) != 0) } else { None }
}

///|
#derive(Eq, @debug.Debug)
pub struct LegacySdrChannelInfo {
  record_id : Int32
  channels : Array[LegacySdrChannel]
  messaging_interrupt_raw : Byte
  event_buffer_interrupt_raw : Byte
  reserved_raw : Byte
  raw : Bytes
}

///|
pub extend LegacySdrChannelInfo with Eq::{equal, not_equal}

///|
pub extend LegacySdrChannelInfo with @debug.Debug::{to_repr}

///|
/// Decode exactly one legacy version-01h, type-14h record (Table 43-10).
/// The normal version-51h SDR parser remains unchanged.
pub fn decode_sdr_legacy_channel_info(raw : Bytes) -> LegacySdrChannelInfo raise ProtocolError {
  guard raw.length() == 16 else {
    raise invalid("legacy SDR channel record must contain 16 bytes")
  }
  guard raw[2] == 0x01 && raw[3] == 0x14 && raw[4] == 11 else {
    raise invalid("legacy SDR channel record requires version 01h, type 14h and length 11")
  }
  {
    record_id: u16(raw, 0),
    channels: Array::makei(8, index => { index, raw: raw[5 + index] }),
    messaging_interrupt_raw: raw[13],
    event_buffer_interrupt_raw: raw[14],
    reserved_raw: raw[15],
    raw,
  }
}
