///|
test "SOL payload status separates raw capacity and all 16 instance bits" {
  for raw in 0..<256 {
    let value = raw.to_byte()
    let status = Response::{
      completion_code: 0,
      data: Bytes::from_array([value, 0x01, 0x80]),
    }.sol_payload_status()
    let nibble = raw & 15
    assert_eq(status.capacity_raw, value)
    assert_eq(status.simultaneous_capacity(), if nibble == 0 { None } else { Some(nibble) })
    assert_eq(status.active_mask, 0x8001)
    assert_eq(status.active_instances(), [1, 16])
  }
  let all = Response::{ completion_code: 0, data: b"\x0f\xff\xff", }.sol_payload_status()
  assert_eq(all.active_instances(), [for i in 1..=16 => i])
}

///|
test "SOL payload status rejects mismatched sizes and unsuccessful responses" {
  for data in [b"", b"\x00", b"\x02\x00", b"\x02\x00\x00\x00"] {
    try Response::{ completion_code: 0, data, }.sol_payload_status() catch {
      ProtocolError(message) => assert_eq(message, "Get SOL Payload Activation Status payload must contain 3 bytes")
    } noraise {
      _ => fail("incorrect status payload length accepted")
    }
  }
  try Response::{ completion_code: 0xc1, data: b"\x01\x00\x00", }.sol_payload_status() catch {
    ProtocolError(message) => assert_eq(message, "Get SOL Payload Activation Status failed (completion code 193)")
  } noraise {
    _ => fail("unsuccessful command was displayed as inactive")
  }
}
