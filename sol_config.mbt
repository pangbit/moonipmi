///|
/// The reported SOL Enable setting, not permission or an active instance.
#derive(Eq, @debug.Debug)
pub struct SolEnableConfig {
  revision : Byte
  flags_raw : Byte
}

///|
pub extend SolEnableConfig with Eq::{equal, not_equal}

///|
pub extend SolEnableConfig with @debug.Debug::{to_repr}

///|
pub fn SolEnableConfig::configured_enabled(self : SolEnableConfig) -> Bool {
  (self.flags_raw & 1) != 0
}

///|
#derive(Eq, @debug.Debug)
pub struct SolBufferingConfig {
  revision : Byte
  accumulation_raw : Byte
  threshold_raw : Byte
}

///|
pub extend SolBufferingConfig with Eq::{equal, not_equal}

///|
pub extend SolBufferingConfig with @debug.Debug::{to_repr}

///|
pub fn SolBufferingConfig::accumulation_ms(self : SolBufferingConfig) -> Int32? {
  if self.accumulation_raw == 0 { None } else { Some(self.accumulation_raw.to_int() * 5) }
}

///|
pub fn SolBufferingConfig::character_threshold(self : SolBufferingConfig) -> Int32? {
  if self.threshold_raw == 0 { None } else { Some(self.threshold_raw.to_int()) }
}

///|
#derive(Eq, @debug.Debug)
pub struct SolRetryConfig {
  revision : Byte
  count_raw : Byte
  interval_raw : Byte
}

///|
pub extend SolRetryConfig with Eq::{equal, not_equal}

///|
pub extend SolRetryConfig with @debug.Debug::{to_repr}

///|
pub fn SolRetryConfig::retry_count(self : SolRetryConfig) -> Int32 {
  (self.count_raw & 7).to_int()
}

///|
/// A zero interval is back-to-back if retries are configured. This does
/// not control or measure when a retry takes place.
pub fn SolRetryConfig::configured_interval_ms(self : SolRetryConfig) -> Int32 {
  self.interval_raw.to_int() * 10
}

///|
pub fn Response::sol_enable_config(self : Response) -> SolEnableConfig raise ProtocolError {
  let data = command_data(self, "Get SOL Enable configuration")
  guard data.length() == 2 else {
    raise invalid("SOL Enable configuration requires a revision and one value byte")
  }
  { revision: data[0], flags_raw: data[1] }
}

///|
pub fn Response::sol_buffering_config(self : Response) -> SolBufferingConfig raise ProtocolError {
  let data = command_data(self, "Get SOL buffering configuration")
  guard data.length() == 3 else {
    raise invalid("SOL buffering configuration requires a revision and two value bytes")
  }
  { revision: data[0], accumulation_raw: data[1], threshold_raw: data[2] }
}

///|
pub fn Response::sol_retry_config(self : Response) -> SolRetryConfig raise ProtocolError {
  let data = command_data(self, "Get SOL retry configuration")
  guard data.length() == 3 else {
    raise invalid("SOL retry configuration requires a revision and two value bytes")
  }
  { revision: data[0], count_raw: data[1], interval_raw: data[2] }
}

///|
async fn Client::sol_config_response(
  self : Client,
  channel : Int32,
  parameter : Byte,
) -> Response {
  guard (channel >= 1 && channel <= 11) || channel == 14 else {
    raise invalid("SOL configuration channel must be 1..11 or 14")
  }
  self.exchange(0x0c, 0x22, Bytes::from_array([channel.to_byte(), parameter, 0, 0]))
}

///|
/// One explicit Get SOL Configuration Parameters read (#1, Table 26-5).
pub async fn Client::sol_enable_config(self : Client, channel : Int32) -> SolEnableConfig {
  self.sol_config_response(channel, 1).sol_enable_config()
}

///|
/// Read only the configured accumulation and send threshold (#3).
pub async fn Client::sol_buffering_config(self : Client, channel : Int32) -> SolBufferingConfig {
  self.sol_config_response(channel, 3).sol_buffering_config()
}

///|
/// Read only the configured retry count and interval (#4).
pub async fn Client::sol_retry_config(self : Client, channel : Int32) -> SolRetryConfig {
  self.sol_config_response(channel, 4).sol_retry_config()
}
