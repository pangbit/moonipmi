///|
/// Two saved frames with matching fixed Get Device ID headers. Their
/// contents do not prove they came from any particular device or session.
#derive(Eq, @debug.Debug)
pub struct HostDeviceIdExchange {
  kind : HostInterfaceKind
  bt_sequence : Byte?
  reported : DeviceId
  response_data : Bytes
}

///|
pub extend HostDeviceIdExchange with Eq::{equal, not_equal}

///|
pub extend HostDeviceIdExchange with @debug.Debug::{to_repr}

///|
/// Inspect one direct LUN-0 Get Device ID pair in KCS, SMIC, BT or single-part
/// SSIF framing (IPMI §§9.2–3, 10.14–15, 11.1–3, 12.2/12.4 and 20.1).
/// Saved SSIF files start at SMBus CMD, then the block count and IPMI message;
/// they do not include addresses, PEC or multipart blocks. Nothing is sent.
pub fn decode_host_device_id_exchange(
  kind : HostInterfaceKind,
  request : Bytes,
  response : Bytes,
) -> HostDeviceIdExchange raise ProtocolError {
  guard response.length() <= 256 else {
    raise invalid("host Get Device ID response exceeds 256 bytes")
  }
  let (bt_sequence, completion_offset) = match kind {
    Kcs | Smic => {
      guard request == b"\x18\x01" else {
        raise invalid("expected a saved LUN-0 Get Device ID request")
      }
      guard response.length() >= 3 else {
        raise invalid("missing host Get Device ID response header")
      }
      guard response[0] == 0x1c && response[1] == 0x01 else {
        raise invalid("host Get Device ID response header does not match")
      }
      (None, 2)
    }
    Bt => {
      guard request.length() == 4 && request[0] == 3 &&
        request[1] == 0x18 && request[3] == 0x01 else {
        raise invalid("expected a saved BT LUN-0 Get Device ID request")
      }
      guard response.length() >= 5 && response.length() - 1 == response[0].to_int() else {
        raise invalid("invalid BT Get Device ID response length")
      }
      guard response[1] == 0x1c && response[3] == 0x01 else {
        raise invalid("BT Get Device ID response header does not match")
      }
      guard response[2] == request[2] else {
        raise invalid("BT Get Device ID response sequence does not match")
      }
      (Some(request[2]), 4)
    }
    Ssif => {
      guard request == b"\x02\x02\x18\x01" else {
        raise invalid("expected a saved single-part SSIF LUN-0 Get Device ID request")
      }
      guard response.length() >= 5 && response.length() <= 34 &&
        response.length() - 2 == response[1].to_int() else {
        raise invalid("invalid SSIF Get Device ID block count")
      }
      guard response[0] == 0x03 && response[2] == 0x1c && response[3] == 0x01 else {
        raise invalid("expected a single-part SSIF Get Device ID reply block")
      }
      (None, 4)
    }
  }
  let response_data = slice(response, completion_offset + 1, response.length())
  let reported = Response::{
    completion_code: response[completion_offset].to_int(),
    data: response_data,
  }.device_id()
  { kind, bt_sequence, reported, response_data }
}
