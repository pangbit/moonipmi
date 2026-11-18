///|
fn Response::discovered_lan(self : Response) -> Bool {
  // ipmi_get_channel_medium treats completion/length failures as non-LAN.
  if self.completion_code != 0 || self.data.length() != 9 {
    return false
  }
  let medium = self.data[1].to_int() & 127
  medium == 4 || medium == 6
}

///|
async fn Client::find_lan_channel_from(self : Client, start : Byte) -> Int32? {
  for channel in start.to_int()..<14 {
    // The reference helper rejects channel zero before sending a request.
    if channel == 0 {
      continue
    }
    let response = self.exchange(6, 0x42, Bytes::from_array([byte(channel)]))
    if response.discovered_lan() {
      return Some(channel)
    }
  }
  None
}

///|
/// Find the first LAN channel among start..13 on this connected BMC only.
/// Like ipmitool 1.8.19, skip zero without querying, exclude 14, and skip
/// nonzero completions or malformed channel-info lengths. Return the queried
/// channel, not the channel byte in its response. I/O/framing errors still abort.
///
/// ```moonbit nocheck
/// pub async fn choose_lan(client : @moonipmi.Client) -> Int32? {
///   client.find_lan_channel(timeout_ms=1000)
/// }
/// ```
pub async fn Client::find_lan_channel(
  self : Client,
  start~ : Byte = 1,
  timeout_ms~ : Int32 = 10000,
) -> Int32? {
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    self.find_lan_channel_from(start)
  })
}

///|
async fn Client::require_lan_channel(self : Client) -> Int32 {
  guard self.find_lan_channel_from(1) is Some(channel) else {
    raise invalid("no LAN channel found in 1..13")
  }
  channel
}

///|
/// Match the discovery/read order of `lan print` without a channel argument.
/// Return the selected channel and all 21 parameter results. The deadline covers
/// discovery and acquisition together, including the two selected-channel checks.
pub async fn Client::lan_configuration_auto(
  self : Client,
  timeout_ms~ : Int32 = 10000,
) -> (Int32, Array[LanParameterResult]) {
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    let channel = self.require_lan_channel()
    (channel, self.lan_configuration(channel, timeout_ms~))
  })
}

///|
/// Match `lan alert print` without a channel: discovery, one selected-channel
/// check, then the existing bounded enumeration, retaining per-entry failures.
pub async fn Client::lan_alerts_auto(
  self : Client,
  timeout_ms~ : Int32 = 10000,
) -> (Int32, LanAlerts) {
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    let channel = self.require_lan_channel()
    (channel, self.lan_alerts(channel, timeout_ms~))
  })
}

///|
/// Match `lan stats get` without a channel: discovery, two selected-channel
/// checks and a non-clearing statistics read, sharing one overall deadline.
pub async fn Client::lan_statistics_auto(
  self : Client,
  timeout_ms~ : Int32 = 10000,
) -> (Int32, LanStatistics) {
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    let channel = self.require_lan_channel()
    (channel, self.lan_statistics(channel, timeout_ms~))
  })
}
