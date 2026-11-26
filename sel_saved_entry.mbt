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
/// Outcomes for a saved Get SEL Info reply (§31.2) and optional whole-entry pairs.
pub(all) enum SavedSelEntryCount {
  ReportedZeroOnly
  Compared(reported~ : Int32, saved~ : Int32)
}

///|
/// Read the raw 32-bit SEL clock from a saved direct LUN-0 reply (§31.10).
pub fn decode_saved_sel_time(reply : Bytes) -> UInt32 raise ProtocolError {
  saved_storage_response(reply, 0x48, "Get SEL Time", max_size=7).sel_clock_time()
}

///|
/// Decode the declared offset in minutes from UTC to SEL time (§31.11a).
/// An explicit zero is present. Only 07ffh is unspecified.
pub fn decode_saved_sel_time_utc_offset_minutes(reply : Bytes) -> Int32? raise ProtocolError {
  saved_storage_response(reply, 0x5c, "Get SEL Time UTC Offset", max_size=5).sel_clock_utc_offset_minutes()
}

///|
/// Decode one saved direct LUN-0 Get SEL Info reply (IPMI §31.2).
pub fn decode_saved_sel_info(info_reply : Bytes) -> SelInfo raise ProtocolError {
  guard info_reply.length() >= 3 && info_reply.length() <= 17 &&
    info_reply[0] == 0x2c && info_reply[1] == 0x40 else {
    raise invalid("expected a saved direct LUN-0 Get SEL Info reply")
  }
  Response::{
    completion_code: info_reply[2].to_int(),
    data: slice(info_reply, 3, info_reply.length()),
  }.sel_info()
}

///|
/// Compare the 16-bit report with a validated chain from a caller-declared
/// common log and batch. A zero report alone has no observed chain count.
pub fn compare_saved_sel_entry_count(
  info_reply : Bytes,
  exchanges : ArrayView[(Bytes, Bytes)],
  same_log_and_batch~ : Bool,
) -> SavedSelEntryCount raise ProtocolError {
  guard same_log_and_batch else {
    raise invalid("declare that the SEL report and entries come from the same log and batch")
  }
  let info = decode_saved_sel_info(info_reply)
  if exchanges.is_empty() {
    guard info.entries == 0 else {
      raise invalid("Get SEL Info reports \{info.entries} entries but no saved entry chain was supplied")
    }
    return ReportedZeroOnly
  }
  let entries = decode_saved_sel_entry_chain(exchanges, same_log_and_batch~)
  Compared(reported=info.entries, saved=entries.length())
}

///|
/// Validate 1..4096 saved whole-entry exchanges from one caller-declared SEL
/// and batch. Entries retain their supplied order, raw rows and reported links.
pub fn decode_saved_sel_entry_chain(
  exchanges : ArrayView[(Bytes, Bytes)],
  same_log_and_batch~ : Bool,
) -> Array[SavedSelEntry] raise ProtocolError {
  guard same_log_and_batch else {
    raise invalid("declare that the SEL exchanges come from the same log and batch")
  }
  guard exchanges.length() >= 1 && exchanges.length() <= 4096 else {
    raise invalid("expected 1..4096 saved SEL entry pairs")
  }
  let entries = []
  let seen : Map[Int32, Bool] = Map([])
  let mut expected : Int32? = Some(0)
  for (request, reply) in exchanges {
    guard expected is Some(selector) else {
      raise invalid("extra saved SEL entry after the end marker")
    }
    let entry = decode_saved_sel_entry(request, reply)
    guard entry.requested_selector == selector else {
      raise invalid("expected saved SEL selector \{selector}, got \{entry.requested_selector}")
    }
    seen[entry.record.record_id] = true
    if entry.next_record_id is Some(next) && seen.contains(next) {
      raise invalid("saved SEL next ID refers to an earlier entry")
    }
    entries.push(entry)
    expected = entry.next_record_id
  }
  if expected is Some(next) {
    raise invalid("missing saved SEL entry for next ID \{next}")
  }
  entries
}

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
