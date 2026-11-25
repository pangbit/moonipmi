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
/// Inspect one direct LUN-0 Get Device ID pair in KCS, SMIC or BT framing
/// (IPMI §§9.2–3, 10.14–15, 11.1–3 and 20.1). There is no command sender
/// or generic request parser; SSIF transport blocks are not accepted.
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
    Ssif => raise invalid("SSIF transport blocks are not supported by this decoder")
  }
  let response_data = slice(response, completion_offset + 1, response.length())
  let reported = Response::{
    completion_code: response[completion_offset].to_int(),
    data: response_data,
  }.device_id()
  { kind, bt_sequence, reported, response_data }
}
