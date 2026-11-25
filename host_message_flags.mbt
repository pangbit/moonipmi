///|
/// One reported host message-flags byte. Known flags do not reveal a count
/// or consume a message. OEM and reserved bits remain opaque in raw.
#derive(Eq, @debug.Debug)
pub struct HostMessageFlags {
  raw : Byte
}

///|
pub extend HostMessageFlags with Eq::{equal, not_equal}

///|
pub extend HostMessageFlags with @debug.Debug::{to_repr}

///|
pub fn HostMessageFlags::receive_available(self : HostMessageFlags) -> Bool {
  (self.raw & 1) != 0
}

///|
pub fn HostMessageFlags::event_buffer_full(self : HostMessageFlags) -> Bool {
  (self.raw & 2) != 0
}

///|
pub fn HostMessageFlags::watchdog_pre_timeout(self : HostMessageFlags) -> Bool {
  (self.raw & 8) != 0
}

///|
/// Decode a saved successful Get Message Flags payload (IPMI Table 22-5).
pub fn decode_host_message_flags(payload : Bytes) -> HostMessageFlags raise ProtocolError {
  guard payload.length() == 1 else {
    raise invalid("Get Message Flags payload must contain 1 byte")
  }
  { raw: payload[0] }
}

///|
/// Use with an already obtained response. No queue access or driver operation.
pub fn Response::host_message_flags(self : Response) -> HostMessageFlags raise ProtocolError {
  decode_host_message_flags(command_data(self, "Get Message Flags"))
}
