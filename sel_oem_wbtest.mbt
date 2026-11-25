///|
fn stored_oem(kind : Byte, body : Bytes) -> SelOemBody? raise ProtocolError {
  decode_sel_record(Bytes::from_array([1, 0, kind]) + body).oem_body()
}

///|
test "stored OEM SEL accepts both timestamped boundary types and raw manufacturer bytes" {
  let header = b"\x01\x02\x03\x04\x34\x12\xa5"
  let payload = b"\x00\x10\x20\x30\xfe\xff"
  for kind in [0xc0, 0xdf] {
    assert_eq(
      stored_oem(kind.to_byte(), header + payload),
      Some(
        Timestamped(timestamp=0x04030201U, manufacturer_raw=0xa51234, payload~),
      ),
    )
  }
}

///|
test "stored OEM SEL untimed boundaries never extract apparent timestamp or manufacturer" {
  let body = b"\x00\x00\x00\x20\x34\x12\xa5\x01\x02\x03\x04\x05\x06"
  assert_eq(stored_oem(0xe0, body), Some(Untimed(body)))
  assert_eq(stored_oem(0xff, body), Some(Untimed(body)))
  assert_eq(stored_oem(0xbf, body), None)
  assert_eq(stored_oem(2, body), None)
}
