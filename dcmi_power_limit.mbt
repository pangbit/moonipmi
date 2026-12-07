///|
/// Reported cap settings from Get DCMI Power Limit. The raw response data
/// retains the group identifier and reserved bytes.
#derive(Eq, @debug.Debug)
pub struct DcmiPowerLimitSettings {
  exception_action : Byte
  limit_watts : Int32
  correction_time_ms : UInt32
  sampling_period_seconds : Int32
  raw : Bytes
}

///|
pub extend DcmiPowerLimitSettings with Eq::{equal, not_equal}

///|
pub extend DcmiPowerLimitSettings with @debug.Debug::{to_repr}

///|
/// An inactive cap can still have stored settings. If the peer sends only the
/// group identifier with completion 80h, the settings are unavailable.
#derive(Eq, @debug.Debug)
pub(all) enum DcmiPowerLimit {
  Active(DcmiPowerLimitSettings)
  Inactive(DcmiPowerLimitSettings?)
}

///|
pub extend DcmiPowerLimit with Eq::{equal, not_equal}

///|
pub extend DcmiPowerLimit with @debug.Debug::{to_repr}

///|
/// Decode a Get DCMI Power Limit response (DCMI 1.5 Table 6-17).
pub fn Response::dcmi_power_limit(
  self : Response,
) -> DcmiPowerLimit raise ProtocolError {
  let inactive = self.completion_code == 0x80
  let data = if inactive {
    self.data
  } else {
    command_data(self, "Get DCMI Power Limit")
  }
  if inactive && data == b"\xdc" {
    return Inactive(None)
  }
  guard data.length() == 14 && data[0] == 0xdc else {
    raise invalid("DCMI power limit response layout is invalid")
  }
  let settings = {
    exception_action: data[3],
    limit_watts: u16(data, 4),
    correction_time_ms: u32(data, 6),
    sampling_period_seconds: u16(data, 12),
    raw: data,
  }
  if inactive {
    Inactive(Some(settings))
  } else {
    Active(settings)
  }
}

///|
/// Read configured power limit settings with one request to the current peer.
pub async fn Client::dcmi_power_limit(self : Client) -> DcmiPowerLimit {
  self.exchange(0x2c, 0x03, b"\xdc\x00\x00").dcmi_power_limit()
}
