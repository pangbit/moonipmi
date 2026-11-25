///|
/// Decode one previously saved direct LUN-0 Get Self Test Results exchange
/// (IPMI §20.4) from logical message bytes. This does not run a test and
/// does not treat an IPMI completion failure as a stored result.
pub fn decode_saved_self_test(
  request : Bytes,
  reply : Bytes,
) -> SelfTestResult raise ProtocolError {
  guard request == b"\x18\x04" else {
    raise invalid("expected a saved direct LUN-0 Get Self Test Results request")
  }
  guard reply.length() >= 3 && reply[0] == 0x1c && reply[1] == 0x04 else {
    raise invalid("saved Get Self Test Results reply header does not match")
  }
  guard reply.length() <= 5 else {
    raise invalid("saved Get Self Test Results reply exceeds five bytes")
  }
  Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.self_test()
}
