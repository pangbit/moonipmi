///|
/// An already obtained event-buffer record. Its raw data remain independent
/// from a captured SEL repository or physical asset.
#derive(Eq, @debug.Debug)
pub struct HostBufferedEvent {
  record : SelRecord
}

///|
pub extend HostBufferedEvent with Eq::{equal, not_equal}

///|
pub extend HostBufferedEvent with @debug.Debug::{to_repr}

///|
/// A nonreserved ID is reported, not verified in a repository. FFFFh can be
/// a dummy when logging is unavailable; neither that nor 0000h is an entry ID.
pub fn HostBufferedEvent::reported_sel_id(self : HostBufferedEvent) -> Int32? {
  let id = self.record.record_id
  if id == 0 || id == 65535 { None } else { Some(id) }
}

///|
/// Decode the saved successful payload from Table 22-11. This does not read
/// or clear a controller's event message buffer.
pub fn decode_host_buffered_event(raw : Bytes) -> HostBufferedEvent raise ProtocolError {
  { record: decode_sel_record(raw) }
}

///|
/// Interpret an already received reply. The special empty completion code
/// has no record. Other command failures are distinct from an empty buffer.
pub fn Response::host_buffered_event(self : Response) -> HostBufferedEvent? raise ProtocolError {
  if self.completion_code == 0x80 {
    guard self.data.is_empty() else {
      raise invalid("Read Event Message Buffer empty completion has a payload")
    }
    None
  } else {
    let raw = command_data(self, "Read Event Message Buffer")
    Some(decode_host_buffered_event(raw))
  }
}
