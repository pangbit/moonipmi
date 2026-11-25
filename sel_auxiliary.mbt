///|
/// Explicit Get Auxiliary Log Status selector. It never selects an SEL queue.
#derive(Eq, @debug.Debug)
pub(all) enum SelAuxiliaryLog {
  MachineCheckLog
  OemLogOne
  OemLogTwo
}

///|
pub extend SelAuxiliaryLog with Eq::{equal, not_equal}

///|
pub extend SelAuxiliaryLog with @debug.Debug::{to_repr}

///|
fn SelAuxiliaryLog::selector(self : SelAuxiliaryLog) -> Byte {
  match self {
    MachineCheckLog => 0
    OemLogOne => 1
    OemLogTwo => 2
  }
}

///|
/// Optional MCA count or an opaque OEM status record. The OEM bytes are not
/// interpreted as counters, health, log entries or commands.
#derive(Eq, @debug.Debug)
pub(all) enum SelAuxiliaryDetail {
  MachineCheckCount(UInt32?)
  OemAuxiliaryStatus(UInt32, Bytes)
}

///|
pub extend SelAuxiliaryDetail with Eq::{equal, not_equal}

///|
pub extend SelAuxiliaryDetail with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct SelAuxiliaryStatus {
  log : SelAuxiliaryLog
  last_addition : UInt32
  detail : SelAuxiliaryDetail
  raw : Bytes
}

///|
pub extend SelAuxiliaryStatus with Eq::{equal, not_equal}

///|
pub extend SelAuxiliaryStatus with @debug.Debug::{to_repr}

///|
pub fn Response::sel_auxiliary_status(
  self : Response,
  log : SelAuxiliaryLog,
) -> SelAuxiliaryStatus raise ProtocolError {
  let data = command_data(self, "Get Auxiliary Log Status")
  // Table 31-12 gives two response layouts selected by the request byte.
  let detail = match log {
    MachineCheckLog => {
      guard data.length() == 8 else {
        raise invalid("MCA Auxiliary Log Status payload must contain 8 bytes")
      }
      let count = u32(data, 4)
      MachineCheckCount(if count == 0xffffffffU { None } else { Some(count) })
    }
    OemLogOne | OemLogTwo => {
      guard data.length() == 15 else {
        raise invalid("OEM Auxiliary Log Status payload must contain 15 bytes")
      }
      let enterprise = u16(data, 4).reinterpret_as_uint() | (data[6].to_uint() << 16)
      OemAuxiliaryStatus(enterprise, slice(data, 7, 15))
    }
  }
  { log, last_addition: u32(data, 0), detail, raw: data }
}

///|
/// One optional metadata read; never consumes entries or changes either log.
pub async fn Client::sel_auxiliary_status(self : Client, log : SelAuxiliaryLog) -> SelAuxiliaryStatus {
  self.exchange(0x0a, 0x5a, Bytes::from_array([log.selector()])).sel_auxiliary_status(log)
}
