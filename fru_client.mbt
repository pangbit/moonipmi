///|
#derive(Eq, @debug.Debug)
pub struct FruInfo {
  size_bytes : Int32
  word_access : Bool
}

///|
pub extend FruInfo with Eq::{equal, not_equal}

///|
pub extend FruInfo with @debug.Debug::{to_repr}

///|
pub fn Response::fru_info(self : Response) -> FruInfo raise ProtocolError {
  let d = command_data(self, "Get FRU Inventory Area Info")
  guard d.length() == 3 && (d[2].to_int() & 0xfe) == 0 else {
    raise invalid("invalid FRU Inventory Area Info")
  }
  // The inventory size is in bytes even on word-access devices (§34.1).
  { size_bytes: u16(d, 0), word_access: d[2] == 1, }
}

///|
pub async fn Client::fru_info(self : Client, device_id : Byte) -> FruInfo {
  check_fru_device_id(device_id)
  self.fru_info_response(device_id).fru_info()
}

///|
fn check_fru_device_id(device_id : Byte) -> Unit raise ProtocolError {
  guard device_id != 0xff else { raise invalid("reserved FRU device ID") }
}

///|
async fn Client::fru_info_response(self : Client, device_id : Byte) -> Response {
  self.exchange(0x0a, 0x10, Bytes::from_array([device_id]))
}

///|
/// Read one explicitly selected local FRU device. No SDR discovery or bridging.
/// At most max_bytes (8..65535, default 8192), within an overall timeout
/// (1..60000 ms, default 10000). Requests start at up to 16 bytes and can
/// fall back to 8 after a Read FRU Data CAh completion. No partial results.
pub async fn Client::fru_inventory(
  self : Client,
  device_id : Byte,
  max_bytes~ : Int32 = 8192,
  timeout_ms~ : Int32 = 10000,
) -> FruInventory {
  self.fru_inventory_required(device_id, max_bytes, timeout_ms, restart_busy=false)
}

///|
/// Opt in to one complete restart after a Read FRU Data 81h Device Busy
/// completion. The original deadline still applies. The incomplete bytes
/// are discarded before re-reading area info and starting again at offset 0.
/// This restart does not apply to other completions or Area Info failures.
pub async fn Client::fru_inventory_with_busy_retry(
  self : Client,
  device_id : Byte,
  max_bytes~ : Int32 = 8192,
  timeout_ms~ : Int32 = 10000,
) -> FruInventory {
  self.fru_inventory_required(device_id, max_bytes, timeout_ms, restart_busy=true)
}

///|
async fn Client::fru_inventory_required(
  self : Client,
  device_id : Byte,
  max_bytes : Int32,
  timeout_ms : Int32,
  restart_busy~ : Bool,
) -> FruInventory {
  match self.read_fru_inventory(device_id, max_bytes, timeout_ms, restart_busy~) {
    Ok(inventory) => inventory
    Err(code) => {
      self.abort()
      raise invalid(
        "Get FRU Inventory Area Info failed (completion code \{code})",
      )
    }
  }
}

///|
/// Read the same bounded local inventory, returning an Area Info completion
/// code separately so a caller listing multiple FRUs can continue. Transport,
/// invalid inventories and later data-read errors still raise.
pub async fn Client::fru_inventory_result(
  self : Client,
  device_id : Byte,
  max_bytes~ : Int32 = 8192,
  timeout_ms~ : Int32 = 10000,
) -> Result[FruInventory, Int32] {
  self.read_fru_inventory(device_id, max_bytes, timeout_ms, restart_busy=false)
}

///|
priv enum FruReadAttempt {
  ReadBusy
  ReadFinished(Result[FruInventory, Int32])
}

///|
async fn Client::read_fru_inventory(
  self : Client,
  device_id : Byte,
  max_bytes : Int32,
  timeout_ms : Int32,
  restart_busy~ : Bool,
) -> Result[FruInventory, Int32] {
  check_fru_device_id(device_id)
  guard max_bytes >= 8 && max_bytes <= 65535 else {
    raise invalid("FRU byte limit must be in 8..65535")
  }
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    match self.fru_read_attempt(device_id, max_bytes, pause_at_busy=restart_busy) {
      ReadFinished(result) => result
      ReadBusy => {
        // §34.2: wait at least 30 ms before another attempt. A new attempt
        // cannot accidentally keep an old prefix after a replacement.
        @async.sleep(30)
        match self.fru_read_attempt(device_id, max_bytes, pause_at_busy=false) {
          ReadFinished(result) => result
          ReadBusy => raise invalid("Read FRU Data failed (completion code 129)")
        }
      }
    }
  })
}

///|
async fn Client::fru_read_attempt(
  self : Client,
  device_id : Byte,
  max_bytes : Int32,
  pause_at_busy~ : Bool,
) -> FruReadAttempt {
  let response = self.fru_info_response(device_id)
  if response.completion_code != 0 {
    return ReadFinished(Err(response.completion_code))
  }
  let info = response.fru_info()
  guard info.size_bytes >= 8 && info.size_bytes <= max_bytes else {
    raise invalid("FRU inventory exceeds byte limit or is too small")
  }
  guard !info.word_access || info.size_bytes % 2 == 0 else {
    raise invalid("word-access FRU size must be even")
  }
  let data : Array[Byte] = []
  let mut chunk_limit = 16
  while data.length() < info.size_bytes {
    let count = (info.size_bytes - data.length()).min(chunk_limit)
    let offset = if info.word_access {
      data.length() / 2
    } else {
      data.length()
    }
    let request = Bytes::from_array([
      device_id,
      byte(offset),
      byte(offset >> 8),
      byte(count),
    ])
    let response = self.exchange(0x0a, 0x11, request)
    if response.completion_code == 0xca && count > 8 {
      // CAh reports a request-size limit. Continue at the same offset with
      // an even count and keep the chunks already accepted in this attempt.
      chunk_limit = 8
      continue
    }
    if pause_at_busy && response.completion_code == 0x81 {
      return ReadBusy
    }
    let chunk = command_data(response, "Read FRU Data")
    guard chunk.length() >= 1 else {
      raise invalid("missing FRU returned count")
    }
    // Response count is access units; request count above is always bytes.
    let returned = chunk[0].to_int() * (if info.word_access { 2 } else { 1 })
    guard returned > 0 && returned <= count && chunk.length() == returned + 1 else {
      raise invalid("FRU returned count or length mismatch")
    }
    append(data, slice(chunk, 1, chunk.length()))
  }
  ReadFinished(Ok(decode_fru_inventory(Bytes::from_array(data))))
}
