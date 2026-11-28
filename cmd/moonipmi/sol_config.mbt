///|
priv enum SolConfigField {
  SolEnabled
  SolBuffering
  SolRetries
  SolRateNonvolatile
  SolRateVolatile
}

///|
async fn run_sol_config(
  client : @ipmi.Client,
  channel : Int32,
  field : SolConfigField,
) -> Unit {
  let lines = match field {
    SolEnabled => {
      let config = client.sol_enable_config(channel)
      let value = if config.configured_enabled() { "yes" } else { "no" }
      [
        "SOL enable setting on channel \{channel} (reported configuration)",
        "  Revision (raw)    : 0x\{config.revision.to_hex()}",
        "  Configured Enabled: \{value} (raw 0x\{config.flags_raw.to_hex()})",
      ]
    }
    SolBuffering => {
      let config = client.sol_buffering_config(channel)
      let accumulation = config
        .accumulation_ms()
        .map(ms => "\{ms} ms")
        .unwrap_or("unrecognized")
      let threshold = config
        .character_threshold()
        .map(count => count.to_string())
        .unwrap_or("unrecognized")
      [
        "SOL buffering on channel \{channel} (reported configuration)",
        "  Revision (raw)    : 0x\{config.revision.to_hex()}",
        "  Accumulation      : \{accumulation} (raw 0x\{config.accumulation_raw.to_hex()})",
        "  Send Threshold    : \{threshold} (raw 0x\{config.threshold_raw.to_hex()})",
      ]
    }
    SolRetries => {
      let config = client.sol_retry_config(channel)
      let count = config.retry_count()
      let retries = if count == 0 { "no retries" } else { count.to_string() }
      let interval = if config.interval_raw == 0 {
        "back-to-back"
      } else {
        "\{config.configured_interval_ms()} ms"
      }
      [
        "SOL retries on channel \{channel} (reported configuration)",
        "  Revision (raw)    : 0x\{config.revision.to_hex()}",
        "  Retry Count       : \{retries} (raw 0x\{config.count_raw.to_hex()})",
        "  Configured Interval: \{interval} (raw 0x\{config.interval_raw.to_hex()})",
      ]
    }
    SolRateNonvolatile | SolRateVolatile => {
      let persisted = field is SolRateNonvolatile
      let config = if persisted {
        client.sol_nonvolatile_bit_rate(channel)
      } else {
        client.sol_volatile_bit_rate(channel)
      }
      let kind = if persisted {
        "nonvolatile bit rate"
      } else {
        "volatile bit rate"
      }
      let rate = match config.setting() {
        Some(FollowsSerialSetting) => "follow serial setting if shared"
        Some(FixedBitsPerSecond(bps)) => "\{bps} bps"
        None => "unrecognized"
      }
      [
        "SOL \{kind} on channel \{channel} (reported configuration)",
        "  Revision (raw)    : 0x\{config.revision.to_hex()}",
        "  Configured Bit Rate: \{rate} (raw 0x\{config.rate_raw.to_hex()})",
      ]
    }
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
