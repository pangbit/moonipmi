///|
/// Whole central SDR returned by one saved direct LUN-0 exchange.
/// Decode a single-part or multipart SSIF Get SDR reply (IPMI §§12.2,
/// 12.4–5, 33.12). The saved reply must contain one complete record on success.
pub fn decode_saved_ssif_sdr_record(
  request : Bytes,
  read_blocks : Bytes,
) -> SavedSdrRepositoryRecord raise ProtocolError {
  guard request.length() == 10 && slice(request, 0, 6) == b"\x02\x08\x28\x23\x00\x00" &&
    request[8] == 0 && request[9] == 0xff else {
    raise invalid("expected one saved SSIF whole repository Get SDR request block")
  }
  let selector = u16(request, 6)
  if read_blocks.length() >= 5 && read_blocks.length() <= 34 &&
    read_blocks[0] == 0x03 && read_blocks[1].to_int() == read_blocks.length() - 2 &&
    read_blocks[2] == 0x2c && read_blocks[3] == 0x23 {
    return saved_ssif_sdr_from_reply(selector, slice(read_blocks, 2, read_blocks.length()))
  }
  guard read_blocks.length() >= 34 && read_blocks.length() <= 300 &&
    slice(read_blocks, 0, 4) == b"\x03\x20\x00\x01" else {
    raise invalid("invalid saved SSIF multipart read start")
  }
  guard read_blocks[4] == 0x2c && read_blocks[5] == 0x23 else {
    raise invalid("saved SSIF Get SDR reply header does not match")
  }
  let message = slice(read_blocks, 4, 34).to_array()
  let mut at = 34
  let mut expected_middle = 0
  let mut ended = false
  while at < read_blocks.length() {
    guard !ended else { raise invalid("unexpected data after saved SSIF read end") }
    guard read_blocks.length() - at >= 3 && read_blocks[at] == 0x09 else {
      raise invalid("expected a saved SSIF read continuation block")
    }
    let count = read_blocks[at + 1].to_int()
    let end = at + 2 + count
    guard count >= 2 && count <= 32 && end <= read_blocks.length() else {
      raise invalid("invalid saved SSIF read block length")
    }
    let block = read_blocks[at + 2].to_int()
    if block == 0xff {
      ended = true
    } else {
      guard count == 32 && block == expected_middle else {
        raise invalid("saved SSIF middle block has wrong size or sequence")
      }
      expected_middle += 1
    }
    guard message.length() + count - 1 <= 255 else {
      raise invalid("saved SSIF response exceeds 255 logical bytes")
    }
    append(message, slice(read_blocks, at + 3, end))
    at = end
  }
  guard ended && message.length() >= 33 else {
    raise invalid("saved SSIF multipart read is incomplete")
  }
  saved_ssif_sdr_from_reply(selector, Bytes::from_array(message))
}

///|
fn saved_ssif_sdr_from_reply(
  selector : Int32,
  bytes : Bytes,
) -> SavedSdrRepositoryRecord raise ProtocolError {
  let data = command_data(
    Response::{ completion_code: bytes[2].to_int(), data: slice(bytes, 3, bytes.length()) },
    "Get SDR",
  )
  guard data.length() >= 2 else { raise invalid("saved SSIF Get SDR reply is missing the next record ID") }
  let next = u16(data, 0)
  let record = decode_sdr_record(slice(data, 2, data.length()))
  let matches = match selector {
    0 => true
    0xffff => next == 0xffff
    id => record.record_id == id
  }
  guard record.record_id != 0xffff && matches else {
    raise invalid("saved SSIF Get SDR record selector does not match the reply")
  }
  { initial_selector: selector, record, next_record_id: if next == 0xffff { None } else { Some(next) } }
}
