///|
fn saved_allocation_response(
  reply : Bytes,
  command : Byte,
  name : String,
) -> Response raise ProtocolError {
  guard reply.length() >= 3 && reply.length() <= 12 &&
    reply[0] == 0x2c && reply[1] == command else {
    raise invalid("expected a saved direct LUN-0 \{name} reply")
  }
  { completion_code: reply[2].to_int(), data: slice(reply, 3, reply.length()) }
}

///|
/// Decode a saved direct LUN-0 Get SEL Allocation Info reply (Table 31-3).
pub fn decode_saved_sel_allocation_info(reply : Bytes) -> SelAllocationInfo raise ProtocolError {
  saved_allocation_response(reply, 0x41, "Get SEL Allocation Info").sel_allocation_info()
}

///|
/// Decode a saved direct LUN-0 Get SDR Repository Allocation Info reply (Table 33-4).
pub fn decode_saved_sdr_allocation_info(reply : Bytes) -> SdrAllocationInfo raise ProtocolError {
  saved_allocation_response(reply, 0x21, "Get SDR Repository Allocation Info").sdr_allocation_info()
}
