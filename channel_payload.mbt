///|
/// Reported channel payload support, not user permission or active payloads.
/// Unknown/reserved bits remain available without acquiring a meaning.
#derive(Eq, @debug.Debug)
pub struct ChannelPayloadSupport {
  standard_mask : Int32
  session_setup_mask : Int32
  oem_mask : Int32
  reserved_raw_mask : Int32
  raw : Bytes
}

///|
pub extend ChannelPayloadSupport with Eq::{equal, not_equal}

///|
pub extend ChannelPayloadSupport with @debug.Debug::{to_repr}

///|
pub fn ChannelPayloadSupport::ipmi_messaging_advertised(self : ChannelPayloadSupport) -> Bool {
  (self.standard_mask & 1) != 0
}

///|
pub fn ChannelPayloadSupport::serial_over_lan_advertised(self : ChannelPayloadSupport) -> Bool {
  (self.standard_mask & 2) != 0
}

///|
pub fn Response::channel_payload_support(self : Response) -> ChannelPayloadSupport raise ProtocolError {
  let data = command_data(self, "Get Channel Payload Support")
  guard data.length() == 8 else {
    raise invalid("Get Channel Payload Support payload must contain 8 bytes")
  }
  {
    standard_mask: u16(data, 0),
    session_setup_mask: u16(data, 2),
    oem_mask: u16(data, 4),
    reserved_raw_mask: u16(data, 6),
    raw: data,
  }
}

///|
/// Read one explicit channel selector on the addressed controller.
/// No discovery, payload activation, privilege change or additional queries.
pub async fn Client::channel_payload_support(self : Client, channel : Int32) -> ChannelPayloadSupport {
  // IPMI §6.3: 0xC and 0xD are reserved; E is current and F is System Interface.
  guard channel >= 0 && channel <= 15 && channel != 12 && channel != 13 else {
    raise invalid("payload channel must be 0..11, 14 or 15")
  }
  self.exchange(6, 0x4e, Bytes::from_array([channel.to_byte()])).channel_payload_support()
}
