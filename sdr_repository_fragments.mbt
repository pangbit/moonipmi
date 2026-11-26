///|
/// One locally reassembled central repository record. The first/last
/// selector is not the identity in the header. The reported next ID is
/// not dereferenced.
#derive(Eq, @debug.Debug)
pub struct SavedSdrRepositoryRecord {
  initial_selector : Int32
  record : SdrRecord
  next_record_id : Int32?
}

///|
pub extend SavedSdrRepositoryRecord with Eq::{equal, not_equal}

///|
pub extend SavedSdrRepositoryRecord with @debug.Debug::{to_repr}

///|
/// The count reported by §33.9 and the number of records in a complete MRS1 chain.
pub struct SdrRepositoryChainCount {
  reported_count : Int32
  saved_count : Int32
}

///|
/// Read the raw four-byte clock value from a saved direct LUN-0 §33.17 reply.
pub fn decode_saved_sdr_repository_time(reply : Bytes) -> UInt32 raise ProtocolError {
  saved_storage_response(reply, 0x28, "Get SDR Repository Time", max_size=7).sdr_clock_time()
}

///|
/// Decode one saved direct LUN-0 Get SDR Repository Info reply (§33.9).
pub fn decode_saved_sdr_repository_info(info_reply : Bytes) -> SdrRepositoryInfo raise ProtocolError {
  guard info_reply.length() >= 3 && info_reply.length() <= 17 &&
    info_reply[0] == 0x2c && info_reply[1] == 0x20 else {
    raise invalid("expected a saved direct LUN-0 Get SDR Repository Info reply")
  }
  Response::{
    completion_code: info_reply[2].to_int(),
    data: slice(info_reply, 3, info_reply.length()),
  }.sdr_repository_info()
}

///|
/// Compare a saved direct LUN-0 Get SDR Repository Info reply with a §33.12
/// chain. The caller declares that all inputs refer to one repository and batch.
pub fn compare_saved_sdr_repository_count(
  info_reply : Bytes,
  captures : ArrayView[Bytes],
  same_repository_and_batch~ : Bool,
) -> SdrRepositoryChainCount raise ProtocolError {
  let info = decode_saved_sdr_repository_info(info_reply)
  let records = decode_sdr_repository_capture_chain(captures, same_repository_and_batch~)
  { reported_count: info.record_count, saved_count: records.length() }
}

///|
/// Check an ordered, nonempty chain of saved central repository Get SDR reads (§33.12).
/// The caller supplies the repository and batch association. Results retain each
/// selector, record and next ID; matching links do not establish an atomic snapshot.
pub fn decode_sdr_repository_capture_chain(
  captures : ArrayView[Bytes],
  same_repository_and_batch~ : Bool,
) -> Array[SavedSdrRepositoryRecord] raise ProtocolError {
  guard same_repository_and_batch else {
    raise invalid("declare that the SDR captures come from the same repository and batch")
  }
  guard captures.length() >= 1 && captures.length() <= 4096 else {
    raise invalid("expected 1..4096 saved SDR repository records")
  }
  let records = []
  let seen : Map[Int32, Bool] = Map([])
  let mut expected : Int32? = Some(0)
  for capture in captures {
    guard expected is Some(selector) else {
      raise invalid("extra SDR repository capture after the end marker")
    }
    let entry = decode_sdr_repository_fragment_capture(capture)
    guard entry.initial_selector == selector else {
      raise invalid("expected saved Get SDR selector \{selector}, got \{entry.initial_selector}")
    }
    seen[entry.record.record_id] = true
    if entry.next_record_id is Some(next) && (next == 0 || seen.contains(next)) {
      raise invalid("saved SDR repository next ID does not identify a new record")
    }
    records.push(entry)
    expected = entry.next_record_id
  }
  if expected is Some(next) {
    raise invalid("missing saved SDR repository record for next ID \{next}")
  }
  records
}

///|
/// Validate a bounded local MRS1 series of saved Get SDR (0A/23)
/// requests and replies, per §33.12. The first reply must contain at
/// least the complete header. Later fragments must select that
/// concrete record and use one consistent nonzero reservation. This
/// does not open a device, acquire a reservation or prove provenance.
pub fn decode_sdr_repository_fragment_capture(
  raw : Bytes,
) -> SavedSdrRepositoryRecord raise ProtocolError {
  guard raw.length() >= 4 && raw.length() <= 3124 &&
    slice(raw, 0, 4) == b"MRS1" else {
    raise invalid("expected a bounded MRS1 SDR repository capture")
  }
  let mut at = 4
  let assembled : Array[Byte] = []
  let mut selector = -1
  let mut actual_id = -1
  let mut next = -1
  let mut reservation = 0
  let mut expected_size = -1
  while at < raw.length() {
    guard expected_size < 0 || assembled.length() < expected_size else {
      raise invalid("unexpected data after the complete SDR repository record")
    }
    guard raw.length() - at >= 8 else {
      raise invalid("truncated MRS1 request pair")
    }
    let current_reservation = u16(raw, at)
    let id = u16(raw, at + 2)
    let offset = raw[at + 4].to_int()
    let count = raw[at + 5].to_int()
    let reply_length = u16(raw, at + 6)
    at += 8
    guard reply_length >= 1 && reply_length <= 263 && reply_length <= raw.length() - at else {
      raise invalid("invalid MRS1 reply length")
    }
    guard offset == assembled.length() else {
      raise invalid("saved SDR repository fragment offset does not continue the record")
    }
    guard count > 0 && (count < 255 || offset == 0) else {
      raise invalid("invalid saved SDR repository request byte count")
    }
    let completion = raw[at].to_int()
    guard completion == 0 else {
      raise invalid("saved Get SDR failed (completion code \{completion})")
    }
    let chunk_size = reply_length - 3
    guard chunk_size > 0 && (count == 255 || chunk_size == count) &&
      chunk_size <= 260 - assembled.length() else {
      raise invalid("saved SDR repository fragment length does not match the request")
    }
    let reported_next = u16(raw, at + 1)
    if selector < 0 {
      guard chunk_size >= 5 else {
        raise invalid("first saved Get SDR reply must contain a complete header")
      }
      actual_id = u16(raw, at + 3)
      let matches = match id {
        0 => true
        0xffff => reported_next == 0xffff
        expected => expected == actual_id
      }
      guard actual_id != 0xffff && matches else {
        raise invalid("saved SDR repository record selector does not match the header")
      }
      guard raw[at + 5] == 0x51 else {
        raise invalid("unsupported SDR record version")
      }
      selector = id
      next = reported_next
      reservation = current_reservation
      expected_size = 5 + raw[at + 7].to_int()
    } else {
      guard id == actual_id else {
        raise invalid("saved SDR repository continuation must select the concrete record ID")
      }
      guard current_reservation != 0 && (reservation == 0 || reservation == current_reservation) else {
        raise invalid("saved SDR repository continuation needs a consistent nonzero reservation")
      }
      guard reported_next == next else {
        raise invalid("saved SDR repository next-record ID changed")
      }
      reservation = current_reservation
    }
    guard chunk_size <= expected_size - assembled.length() else {
      raise invalid("saved SDR repository fragments exceed the declared record length")
    }
    for i in 0..<chunk_size {
      assembled.push(raw[at + 3 + i])
    }
    at += reply_length
    if count == 255 {
      guard expected_size == assembled.length() else {
        raise invalid("saved whole SDR repository reply is incomplete")
      }
    }
  }
  guard selector >= 0 && expected_size == assembled.length() else {
    raise invalid("saved SDR repository capture is incomplete")
  }
  let record = decode_sdr_record(Bytes::from_array(assembled))
  { initial_selector: selector, record, next_record_id: if next == 0xffff { None } else { Some(next) } }
}
