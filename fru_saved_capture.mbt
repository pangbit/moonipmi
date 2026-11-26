///|
/// The declared size/mode and complete inventory from one saved FRU read
/// series. A device ID alone does not identify a FRU across controllers,
/// times, or captures.
#derive(Eq, @debug.Debug)
pub struct SavedFruInventory {
  local_device_id : Byte
  info : FruInfo
  inventory : FruInventory
}

///|
pub extend SavedFruInventory with Eq::{equal, not_equal}

///|
pub extend SavedFruInventory with @debug.Debug::{to_repr}

///|
/// Decode one saved direct LUN-0 Get FRU Inventory Area Info reply (§34.1).
/// The reported size is in bytes for either access mode.
pub fn decode_saved_fru_area_info(reply : Bytes) -> FruInfo raise ProtocolError {
  saved_storage_response(reply, 0x10, "Get FRU Inventory Area Info", max_size=6).fru_info()
}

///|
/// The saved image length relative to the reported inventory area size.
#derive(Eq, @debug.Debug)
pub(all) enum FruImageLengthComparison {
  Equal
  Shorter
  Longer
}

///|
pub extend FruImageLengthComparison with Eq::{equal, not_equal}

///|
pub extend FruImageLengthComparison with @debug.Debug::{to_repr}

///|
/// Compare byte counts for an inventory record and capture identified by the caller.
pub fn FruInfo::compare_image_length(
  self : FruInfo,
  image_bytes : Int64,
  same_record_and_capture~ : Bool,
) -> FruImageLengthComparison raise ProtocolError {
  guard same_record_and_capture else {
    raise invalid("declare that the FRU report and image belong to the same record and capture")
  }
  guard image_bytes >= 0L else { raise invalid("saved FRU image length must be nonnegative") }
  let declared = self.size_bytes.to_int64()
  if image_bytes < declared {
    Shorter
  } else if image_bytes > declared {
    Longer
  } else {
    Equal
  }
}

///|
/// Reassemble one local MFI1 capture of Get FRU Inventory Area Info then
/// Read FRU Data (§§34.1–2). Only saved request data and completion/data
/// replies belong in each pair; no transport wrappers, retries or writes.
pub fn decode_fru_read_capture(
  raw : Bytes,
  max_bytes~ : Int32 = 65535,
) -> SavedFruInventory raise ProtocolError {
  guard max_bytes >= 8 && max_bytes <= 65535 else {
    raise invalid("FRU capture byte limit must be in 8..65535")
  }
  // The extreme wrapper has one pair per byte plus its area-info reply.
  guard raw.length() >= 4 && raw.length() <= 11 + 9 * max_bytes &&
    slice(raw, 0, 4) == b"MFI1" else {
    raise invalid("expected a bounded MFI1 FRU capture")
  }
  guard raw.length() >= 7 else { raise invalid("saved FRU Area Info pair is incomplete") }
  let local_device_id = raw[4]
  check_fru_device_id(local_device_id)
  let info_length = u16(raw, 5)
  guard info_length >= 1 && info_length <= 4 && info_length <= raw.length() - 7 else {
    raise invalid("invalid saved FRU Area Info reply length")
  }
  let info_end = 7 + info_length
  let info = Response::{ completion_code: raw[7].to_int(), data: slice(raw, 8, info_end) }.fru_info()
  guard info.size_bytes >= 8 && info.size_bytes <= max_bytes else {
    raise invalid("saved FRU inventory exceeds byte limit or is too small")
  }
  guard !info.word_access || info.size_bytes % 2 == 0 else {
    raise invalid("word-access FRU size must be even")
  }
  let unit = if info.word_access { 2 } else { 1 }
  let mut at = info_end
  let bytes : Array[Byte] = []
  while at < raw.length() {
    let remaining = info.size_bytes - bytes.length()
    guard remaining > 0 else { raise invalid("unexpected data after the complete FRU inventory") }
    guard raw.length() - at >= 6 else { raise invalid("truncated saved Read FRU Data pair") }
    guard raw[at] == local_device_id else { raise invalid("saved FRU read changed local device ID") }
    let offset = u16(raw, at + 1)
    guard offset == bytes.length() / unit else {
      raise invalid("saved FRU read offset does not continue the inventory")
    }
    let requested_bytes = raw[at + 3].to_int()
    guard requested_bytes > 0 && requested_bytes <= remaining else {
      raise invalid("saved FRU read request has an invalid byte count")
    }
    let reply_length = u16(raw, at + 4)
    at += 6
    guard reply_length >= 1 && reply_length <= 257 && reply_length <= raw.length() - at else {
      raise invalid("invalid saved Read FRU Data reply length")
    }
    let chunk = command_data(
      Response::{ completion_code: raw[at].to_int(), data: slice(raw, at + 1, at + reply_length) },
      "Read FRU Data",
    )
    guard chunk.length() >= 1 else { raise invalid("missing saved FRU returned count") }
    let returned_bytes = chunk[0].to_int() * unit
    guard returned_bytes > 0 && returned_bytes <= requested_bytes &&
      chunk.length() == 1 + returned_bytes else {
      raise invalid("saved FRU returned count or length mismatch")
    }
    append(bytes, slice(chunk, 1, chunk.length()))
    at += reply_length
  }
  guard bytes.length() == info.size_bytes else { raise invalid("saved FRU inventory is incomplete") }
  { local_device_id, info, inventory: decode_fru_inventory(Bytes::from_array(bytes)) }
}
