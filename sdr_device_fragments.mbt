///|
/// Assemble one saved Get Device SDR (04/21) record from an MDS1 capture.
/// This is a local capture wrapper, not an IPMI message format. The
/// wire fields inside follow Table 35-3. No reservation is created,
/// no request is sent, and consistency does not authenticate a source.
pub fn decode_device_sdr_fragment_capture(raw : Bytes) -> DeviceSdrRecord raise ProtocolError {
  let (_, record) = decode_device_sdr_exchange(raw)
  record
}

///|
/// Validate MDS1 captures supplied in read order. The caller declares that
/// all files belong to one device and acquisition batch. Only the recorded
/// selectors, record bytes and links are checked.
pub fn decode_device_sdr_capture_chain(
  captures : ArrayView[Bytes],
  same_device_and_batch~ : Bool,
) -> Array[DeviceSdrRecord] raise ProtocolError {
  guard same_device_and_batch else {
    raise invalid("declare that the Device SDR captures come from the same device and batch")
  }
  guard captures.length() >= 1 && captures.length() <= 4096 else {
    raise invalid("expected 1..4096 saved Device SDR records")
  }
  let records : Array[DeviceSdrRecord] = []
  let seen : Map[Int32, Bool] = Map([])
  let mut expected : Int32? = Some(0)
  for capture in captures {
    guard expected is Some(selector) else {
      raise invalid("extra Device SDR capture after the end marker")
    }
    let (requested, entry) = decode_device_sdr_exchange(capture)
    guard requested == selector else {
      raise invalid("saved Device SDR request does not match the expected selector")
    }
    seen[entry.record.record_id] = true
    if entry.next_record_id is Some(next) && (next == 0 || seen.contains(next)) {
      raise invalid("Device SDR next ID does not identify a new record")
    }
    records.push(entry)
    expected = entry.next_record_id
  }
  if expected is Some(next) {
    raise invalid("missing saved Device SDR for next record ID \{next}")
  }
  records
}

///|
fn decode_device_sdr_exchange(raw : Bytes) -> (Int32, DeviceSdrRecord) raise ProtocolError {
  // Four magic bytes, at most 260 record bytes plus per-pair framing.
  guard raw.length() >= 4 && raw.length() <= 3124 &&
    slice(raw, 0, 4) == b"MDS1" else {
    raise invalid("expected a bounded MDS1 Device SDR capture")
  }
  let mut at = 4
  let assembled : Array[Byte] = []
  let mut requested_id = -1
  let mut next_id = -1
  let mut reservation_id = 0
  let mut expected_size = -1
  while at < raw.length() {
    guard expected_size < 0 || assembled.length() < expected_size else {
      raise invalid("unexpected data after the complete Device SDR")
    }
    guard raw.length() - at >= 8 else {
      raise invalid("truncated MDS1 request pair")
    }
    let current_reservation = u16(raw, at)
    let id = u16(raw, at + 2)
    let offset = raw[at + 4].to_int()
    let count = raw[at + 5].to_int()
    let reply_length = u16(raw, at + 6)
    at += 8
    guard reply_length >= 1 && reply_length <= 263 && reply_length <= raw.length() - at else {
      raise invalid("invalid MDS1 reply length")
    }
    guard offset == assembled.length() else {
      raise invalid("saved Device SDR fragment offset does not continue the record")
    }
    if requested_id < 0 {
      check_device_sdr_id(id)
      guard current_reservation == 0 else {
        raise invalid("saved Device SDR initial request must use reservation zero")
      }
      requested_id = id
    } else {
      guard id == requested_id else { raise invalid("saved Device SDR request changed record selector") }
      guard current_reservation != 0 else { raise invalid("saved Device SDR continuation needs a nonzero reservation") }
      if reservation_id == 0 {
        reservation_id = current_reservation
      } else {
        guard current_reservation == reservation_id else {
          raise invalid("saved Device SDR continuation changed reservation")
        }
      }
    }
    guard count > 0 && (count < 255 || offset == 0) else {
      raise invalid("invalid saved Device SDR request byte count")
    }
    let completion = raw[at].to_int()
    guard completion == 0 else {
      if completion == 0x80 {
        raise invalid("saved Device SDR reports that the record changed")
      } else {
        raise invalid("saved Get Device SDR failed (completion code \{completion})")
      }
    }
    let chunk_size = reply_length - 3
    guard chunk_size > 0 && (count == 255 || chunk_size == count) &&
      chunk_size <= 260 - assembled.length() else {
      raise invalid("saved Device SDR fragment length does not match the request")
    }
    let next = u16(raw, at + 1)
    guard next_id < 0 || next_id == next else { raise invalid("saved Device SDR next-record ID changed") }
    next_id = next
    for i in 0..<chunk_size {
      assembled.push(raw[at + 3 + i])
    }
    at += reply_length
    if assembled.length() >= 5 {
      expected_size = 5 + assembled[4].to_int()
      guard assembled.length() <= expected_size else {
        raise invalid("saved Device SDR fragments exceed the declared record length")
      }
    }
    if count == 255 {
      guard expected_size == assembled.length() else {
        raise invalid("saved whole Device SDR reply is incomplete")
      }
    }
  }
  guard requested_id >= 0 && expected_size == assembled.length() else {
    raise invalid("saved Device SDR capture is incomplete")
  }
  let next_raw = Bytes::from_array([
    next_id.to_byte(), (next_id >> 8).to_byte(),
  ])
  let response = Response::{ completion_code: 0, data: next_raw + Bytes::from_array(assembled) }
  (requested_id, response.device_sdr_record(requested_id))
}
