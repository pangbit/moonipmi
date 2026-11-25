///|
/// One saved whole Get SEL Entry exchange. Record IDs only refer to the
/// reported response. Matching fields do not identify a controller or FRU.
#derive(Eq, @debug.Debug)
pub struct SavedSelEntry {
  requested_selector : Int32
  record : SelRecord
  next_record_id : Int32?
}

///|
pub extend SavedSelEntry with Eq::{equal, not_equal}

///|
pub extend SavedSelEntry with @debug.Debug::{to_repr}

///|
/// Decode direct LUN-0 logical Get SEL Entry (0A/43) messages (§31.5).
/// Requires an entire zero-reservation read, not a partial read or a
/// transport frame. Nothing is sent or used to join other captures.
pub fn decode_saved_sel_entry(
  request : Bytes,
  reply : Bytes,
) -> SavedSelEntry raise ProtocolError {
  guard request.length() == 8 && request[0] == 0x28 && request[1] == 0x43 &&
    request[2] == 0 && request[3] == 0 && request[6] == 0 && request[7] == 0xff else {
    raise invalid("expected a saved direct LUN-0 whole Get SEL Entry request")
  }
  let requested_selector = u16(request, 4)
  guard reply.length() >= 3 && reply[0] == 0x2c && reply[1] == 0x43 else {
    raise invalid("saved Get SEL Entry reply header does not match")
  }
  guard reply.length() <= 21 else {
    raise invalid("saved Get SEL Entry reply exceeds 21 bytes")
  }
  let data = command_data(
    Response::{ completion_code: reply[2].to_int(), data: slice(reply, 3, reply.length()) },
    "Get SEL Entry",
  )
  guard data.length() == 18 else {
    raise invalid("saved Get SEL Entry requires next ID and one complete 16-byte record")
  }
  let next = u16(data, 0)
  let record = decode_sel_record(slice(data, 2, 18))
  let id = record.record_id
  let matches = match requested_selector {
    0 => true
    0xffff => next == 0xffff
    expected => id == expected
  }
  guard id != 0 && id != 0xffff && matches else {
    raise invalid("saved SEL record selector does not match the returned record")
  }
  guard next != 0 && next != id else {
    raise invalid("saved SEL reply reports an invalid next record ID")
  }
  { requested_selector, record, next_record_id: if next == 0xffff { None } else { Some(next) } }
}
