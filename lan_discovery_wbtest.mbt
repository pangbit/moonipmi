///|
test "LAN discovery only accepts complete successful LAN channel replies" {
  let raw = b"\xfe\x84\x01\x81\x57\x01\x00\x00\x00"
  assert_eq(Response::{ completion_code: 0, data: raw, }.discovered_lan(), true)
  assert_eq(
    Response::{ completion_code: 0xd4, data: raw, }.discovered_lan(),
    false,
  )
  for data in [b"", slice(raw, 0, 8), raw + b"\xaa"] {
    assert_eq(Response::{ completion_code: 0, data, }.discovered_lan(), false)
  }
  assert_eq(
    Response::{
      completion_code: 0,
      data: b"\x01\x86\x01\x81\x57\x01\x00\x00\x00",
    }.discovered_lan(),
    true,
  )
  assert_eq(
    Response::{
      completion_code: 0,
      data: b"\x01\x85\x01\x81\x57\x01\x00\x00\x00",
    }.discovered_lan(),
    false,
  )
}
