///|
/// Recorded host interface kind. This enum does not select a device or transport.
#derive(Eq, @debug.Debug)
pub(all) enum HostInterfaceKind {
  Ssif
  Kcs
  Smic
  Bt
}

///|
pub extend HostInterfaceKind with Eq::{equal, not_equal}

///|
pub extend HostInterfaceKind with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct SsifCapabilities {
  flags_raw : Byte
  input_bytes : Byte
  output_bytes : Byte
}

///|
pub extend SsifCapabilities with Eq::{equal, not_equal}

///|
pub extend SsifCapabilities with @debug.Debug::{to_repr}

///|
pub fn SsifCapabilities::transaction_code(self : SsifCapabilities) -> Byte {
  self.flags_raw >> 6
}

///|
pub fn SsifCapabilities::pec_advertised(self : SsifCapabilities) -> Bool {
  (self.flags_raw & 8) != 0
}

///|
pub fn SsifCapabilities::version_code(self : SsifCapabilities) -> Byte {
  self.flags_raw & 7
}

///|
/// KCS/SMIC advertise a single input limit. FFh is at least 255, not exact.
#derive(Eq, @debug.Debug)
pub struct KcsSmicCapabilities {
  flags_raw : Byte
  input_limit_raw : Byte
}

///|
pub extend KcsSmicCapabilities with Eq::{equal, not_equal}

///|
pub extend KcsSmicCapabilities with @debug.Debug::{to_repr}

///|
pub fn KcsSmicCapabilities::version_code(self : KcsSmicCapabilities) -> Byte {
  self.flags_raw & 7
}

///|
/// BT sizes are values for the length field. They do not include that byte.
#derive(Eq, @debug.Debug)
pub struct BtCapabilities {
  outstanding : Byte
  input_length_limit : Byte
  output_length_limit : Byte
  response_seconds : Byte
  recommended_retries : Byte
}

///|
pub extend BtCapabilities with Eq::{equal, not_equal}

///|
pub extend BtCapabilities with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub(all) enum HostInterfaceDetail {
  SsifDetail(SsifCapabilities)
  KcsSmicDetail(KcsSmicCapabilities)
  BtDetail(BtCapabilities)
}

///|
pub extend HostInterfaceDetail with Eq::{equal, not_equal}

///|
pub extend HostInterfaceDetail with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct HostInterfaceCapabilities {
  kind : HostInterfaceKind
  detail : HostInterfaceDetail
  raw : Bytes
}

///|
pub extend HostInterfaceCapabilities with Eq::{equal, not_equal}

///|
pub extend HostInterfaceCapabilities with @debug.Debug::{to_repr}

///|
/// Decode the payload after successful completion (Tables 22-12 and 22-13).
/// No host interface is opened or modified. Reserved values remain in raw.
pub fn decode_host_interface_capabilities(
  kind : HostInterfaceKind,
  raw : Bytes,
) -> HostInterfaceCapabilities raise ProtocolError {
  let detail : HostInterfaceDetail = match kind {
    Ssif => {
      guard raw.length() == 4 else {
        raise invalid("SSIF capability payload must contain 4 bytes")
      }
      guard raw[2] != 0 && raw[3] != 0 else {
        raise invalid("SSIF reported a zero message size")
      }
      SsifDetail({ flags_raw: raw[1], input_bytes: raw[2], output_bytes: raw[3] })
    }
    Kcs | Smic => {
      guard raw.length() == 3 else {
        raise invalid("KCS or SMIC capability payload must contain 3 bytes")
      }
      guard raw[2] != 0 else {
        raise invalid("KCS or SMIC reported a zero input limit")
      }
      KcsSmicDetail({ flags_raw: raw[1], input_limit_raw: raw[2] })
    }
    Bt => {
      guard raw.length() == 5 else {
        raise invalid("BT capability payload must contain 5 bytes")
      }
      guard raw[0] != 0 && raw[1] != 0 && raw[2] != 0 && raw[3] >= 1 &&
        raw[3] <= 30 && raw[4] != 0 else {
        raise invalid("BT capability payload contains an invalid count, size or timeout")
      }
      BtDetail({
        outstanding: raw[0],
        input_length_limit: raw[1],
        output_length_limit: raw[2],
        response_seconds: raw[3],
        recommended_retries: raw[4],
      })
    }
  }
  { kind, detail, raw }
}

///|
/// Use when the caller already has a response. This is not a Client operation.
pub fn Response::host_interface_capabilities(
  self : Response,
  kind : HostInterfaceKind,
) -> HostInterfaceCapabilities raise ProtocolError {
  let name = if kind is Bt { "Get BT Interface Capabilities" } else { "Get System Interface Capabilities" }
  decode_host_interface_capabilities(kind, command_data(self, name))
}
