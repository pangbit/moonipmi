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
  validate_payload_channel(channel)
  self.exchange(6, 0x4e, Bytes::from_array([channel.to_byte()])).channel_payload_support()
}

///|
fn validate_payload_channel(channel : Int32) -> Unit raise ProtocolError {
  // IPMI §6.3: 0xC and 0xD are reserved; E is current and F is System Interface.
  guard channel >= 0 && channel <= 15 && channel != 12 && channel != 13 else {
    raise invalid("payload channel must be 0..11, 14 or 15")
  }
}

///|
/// Assigned standard payload types for explicit format-version inspection.
#derive(Eq, @debug.Debug)
pub(all) enum StandardPayload {
  IpmiMessaging
  SerialOverLan
}

///|
pub extend StandardPayload with Eq::{equal, not_equal}

///|
pub extend StandardPayload with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct ChannelPayloadVersion {
  major : Int32
  minor : Int32
  raw : Byte
}

///|
pub extend ChannelPayloadVersion with Eq::{equal, not_equal}

///|
pub extend ChannelPayloadVersion with @debug.Debug::{to_repr}

///|
pub fn Response::channel_payload_version(self : Response) -> ChannelPayloadVersion raise ProtocolError {
  let data = command_data(self, "Get Channel Payload Version")
  guard data.length() == 1 else {
    raise invalid("Get Channel Payload Version payload must contain 1 byte")
  }
  let raw = data[0]
  let major = (raw >> 4).to_int()
  let minor = (raw & 15).to_int()
  guard major <= 9 && minor <= 9 else {
    raise invalid("channel payload format version is not valid BCD")
  }
  { major, minor, raw }
}

///|
/// One read of a standard payload format version on an explicit channel.
/// Does not check user access, change session state, or activate the payload.
pub async fn Client::channel_payload_version(
  self : Client,
  channel : Int32,
  payload : StandardPayload,
) -> ChannelPayloadVersion {
  validate_payload_channel(channel)
  let number : Byte = match payload {
    IpmiMessaging => 0
    SerialOverLan => 1
  }
  self.exchange(6, 0x4f, Bytes::from_array([channel.to_byte(), number])).channel_payload_version()
}
