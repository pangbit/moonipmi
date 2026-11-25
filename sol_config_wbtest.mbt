///|
test "SOL configuration decodes configured units without inventing reserved values" {
  for raw in 0..<256 {
    let byte_ = raw.to_byte()
    let enabled = Response::{
      completion_code: 0,
      data: Bytes::from_array([0x31, byte_]),
    }.sol_enable_config()
    assert_eq(enabled.revision, 0x31)
    assert_eq(enabled.flags_raw, byte_)
    assert_eq(enabled.configured_enabled(), raw % 2 == 1)
    let response = Response::{
      completion_code: 0,
      data: Bytes::from_array([0xf1, byte_, byte_]),
    }
    let buffering = response.sol_buffering_config()
    assert_eq(buffering.revision, 0xf1)
    assert_eq((buffering.accumulation_raw, buffering.threshold_raw), (byte_, byte_))
    assert_eq(buffering.accumulation_ms(), if raw == 0 { None } else { Some(raw * 5) })
    assert_eq(buffering.character_threshold(), if raw == 0 { None } else { Some(raw) })
    let retry = response.sol_retry_config()
    assert_eq(retry.revision, 0xf1)
    assert_eq((retry.count_raw, retry.interval_raw), (byte_, byte_))
    assert_eq(retry.retry_count(), raw % 8)
    assert_eq(retry.configured_interval_ms(), raw * 10)
    let rate = Response::{ completion_code: 0, data: Bytes::from_array([0x21, byte_]), }.sol_bit_rate_config()
    let expected = match raw % 16 {
      0 => Some(FollowsSerialSetting)
      6 => Some(FixedBitsPerSecond(9600))
      7 => Some(FixedBitsPerSecond(19200))
      8 => Some(FixedBitsPerSecond(38400))
      9 => Some(FixedBitsPerSecond(57600))
      10 => Some(FixedBitsPerSecond(115200))
      _ => None
    }
    assert_eq(rate.setting(), expected)
    assert_eq((rate.revision, rate.rate_raw), (0x21, byte_))
  }
}

///|
test "SOL configuration checks completion before parsing each documented length" {
  for data in [b"", b"\x11", b"\x11\x00\x00\x00"] {
    let response = Response::{ completion_code: 0, data, }
    try response.sol_enable_config() catch {
      ProtocolError(message) => assert_eq(message, "SOL Enable configuration requires a revision and one value byte")
    } noraise {
      _ => fail("malformed SOL Enable value accepted")
    }
    try response.sol_buffering_config() catch {
      ProtocolError(message) => assert_eq(message, "SOL buffering configuration requires a revision and two value bytes")
    } noraise {
      _ => fail("malformed SOL buffering value accepted")
    }
    try response.sol_retry_config() catch {
      ProtocolError(message) => assert_eq(message, "SOL retry configuration requires a revision and two value bytes")
    } noraise {
      _ => fail("malformed SOL retry value accepted")
    }
    try response.sol_bit_rate_config() catch {
      ProtocolError(message) => assert_eq(message, "SOL bit rate configuration requires a revision and one value byte")
    } noraise {
      _ => fail("malformed SOL bit rate accepted")
    }
  }
  try Response::{ completion_code: 0x80, data: b"\x11\x00", }.sol_enable_config() catch {
    ProtocolError(message) => assert_eq(message, "Get SOL Enable configuration failed (completion code 128)")
  } noraise {
    _ => fail("an unsupported parameter was mistaken for disabled configuration")
  }
  try Response::{ completion_code: 0x80, data: b"\x11\x00", }.sol_bit_rate_config() catch {
    ProtocolError(message) => assert_eq(message, "Get SOL bit rate configuration failed (completion code 128)")
  } noraise {
    _ => fail("unsupported bit rate setting was treated as follow serial")
  }
}
