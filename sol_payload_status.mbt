///|
/// Reported SOL simultaneous-instance capacity and activation bits
/// (IPMI Table 24-6). These do not identify sessions, users or destinations.
#derive(Eq, @debug.Debug)
pub struct SolPayloadStatus {
  capacity_raw : Byte
  active_mask : Int32
}

///|
pub extend SolPayloadStatus with Eq::{equal, not_equal}

///|
pub extend SolPayloadStatus with @debug.Debug::{to_repr}

///|
pub fn SolPayloadStatus::simultaneous_capacity(self : SolPayloadStatus) -> Int32? {
  let capacity = (self.capacity_raw & 15).to_int()
  if capacity == 0 { None } else { Some(capacity) }
}

///|
/// The 16 bitmap positions are independent of the simultaneous capacity.
pub fn SolPayloadStatus::active_instances(self : SolPayloadStatus) -> Array[Int32] {
  let active : Array[Int32] = []
  for bit in 0..<16 {
    if (self.active_mask & (1 << bit)) != 0 {
      active.push(bit + 1)
    }
  }
  active
}

///|
pub fn Response::sol_payload_status(self : Response) -> SolPayloadStatus raise ProtocolError {
  let data = command_data(self, "Get SOL Payload Activation Status")
  guard data.length() == 3 else {
    raise invalid("Get SOL Payload Activation Status payload must contain 3 bytes")
  }
  { capacity_raw: data[0], active_mask: u16(data, 1) }
}

///|
/// One Get Payload Activation Status read for standard SOL (06/4A).
/// Does not activate, deactivate, enumerate owners or use an instance.
pub async fn Client::sol_payload_status(self : Client) -> SolPayloadStatus {
  self.exchange(6, 0x4a, b"\x01").sol_payload_status()
}
