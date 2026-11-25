///|
/// A controller's opaque Get Device GUID value (IPMI §20.8). It does not
/// represent the system GUID, a FRU identity, or proof of the peer's identity.
#derive(Eq, @debug.Debug)
pub struct ControllerGuid {
  raw : Bytes
}

///|
pub extend ControllerGuid with Eq::{equal, not_equal}

///|
pub extend ControllerGuid with @debug.Debug::{to_repr}

///|
pub fn Response::controller_guid(self : Response) -> ControllerGuid raise ProtocolError {
  let raw = command_data(self, "Get Device GUID")
  guard raw.length() == 16 else {
    raise invalid("Get Device GUID payload must contain 16 bytes")
  }
  { raw, }
}

///|
/// Get Device GUID (06/08) on the existing session. If unsupported, report
/// the command error without falling back to the separate system GUID (06/37).
pub async fn Client::controller_guid(self : Client) -> ControllerGuid {
  self.exchange(6, 0x08, b"").controller_guid()
}
