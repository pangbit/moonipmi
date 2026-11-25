///|
/// Exact SDR rows from each independent saved capture. Occurrence counts are
/// preserved; identifiers are not used to join different records.
#derive(Eq, @debug.Debug)
pub struct SdrCaptureDiff {
  exact_matches : Int32
  only_before : Array[SdrRecord]
  only_after : Array[SdrRecord]
}

///|
pub extend SdrCaptureDiff with Eq::{equal, not_equal}

///|
pub extend SdrCaptureDiff with @debug.Debug::{to_repr}

///|
/// Original binary framing of a decoded 0x51 SDR record.
pub fn SdrRecord::captured_bytes(self : SdrRecord) -> Bytes {
  Bytes::from_array([
    byte(self.record_id), byte(self.record_id >> 8), 0x51,
    byte(self.record_type), byte(self.data.length()),
  ]) + self.data
}

///|
/// Pair equal SDR rows one-for-one regardless of their position in either
/// capture. No sensor names, record IDs or asset identities are inferred.
pub fn compare_sdr_captures(
  before : Bytes,
  after : Bytes,
  max_records~ : Int32 = 4096,
) -> SdrCaptureDiff raise ProtocolError {
  let old = decode_sdr_capture(before, max_records~) catch {
    ProtocolError(message) => raise invalid("before SDR capture: \{message}")
  }
  let current = decode_sdr_capture(after, max_records~) catch {
    ProtocolError(message) => raise invalid("after SDR capture: \{message}")
  }
  let only_before = unpaired_capture_rows(old, current, row => row.captured_bytes())
  let only_after = unpaired_capture_rows(current, old, row => row.captured_bytes())
  { exact_matches: old.length() - only_before.length(), only_before, only_after }
}
