///|
test "LAN alert count includes zero and preserves reserved bits" {
  let count = lan_response(0, b"\xff\xf0\xaa").lan_alert_count()
  assert_eq(count.maximum_destination, 0)
  assert_eq(count.revision, 255)
  assert_eq(count.raw, b"\xff\xf0\xaa")
  assert_eq(
    lan_response(0, b"\x00\xff").lan_alert_count().maximum_destination,
    15,
  )
}

///|
test "LAN alert fields use reference masks and retain complete responses" {
  let kind = lan_response(0, b"\x00\xfe\xfe\xff\xfd\xaa").lan_alert_type()
  assert_eq(kind.destination, 254)
  assert_eq(kind.acknowledged, true)
  assert_eq(kind.kind, 6)
  assert_eq(kind.kind_description(), "OEM 1")
  assert_eq(kind.timeout_seconds, 255)
  assert_eq(kind.retries, 5)
  assert_eq(kind.raw, b"\x00\xfe\xfe\xff\xfd\xaa")
  assert_eq(
    lan_response(0, b"\x11\x00\x01\x00\x00").lan_alert_type().kind_description(),
    "Unknown",
  )
  let raw = b"\xff\x81\x0f\xfe\xc0\x00\x02\x01\x02\x00\x00\x00\x00\xff\xaa"
  let address = lan_response(0, raw).lan_alert_address()
  assert_eq(address.destination, 129)
  assert_eq(address.format, 0)
  assert_eq(address.revision, 255)
  guard address.ipv4 is Some(ipv4) else { fail("IPv4 alert address missing") }
  assert_eq(ipv4.backup_gateway, false)
  assert_eq(ipv4.address, b"\xc0\x00\x02\x01")
  assert_eq(ipv4.mac_address, b"\x02\x00\x00\x00\x00\xff")
  assert_eq(address.raw, raw)
  let unknown = lan_response(
    0, b"\x11\x00\x1f\x01\xc0\x00\x02\x01\x02\x00\x00\x00\x00\xff",
  ).lan_alert_address()
  assert_eq(unknown.format, 1)
  assert_eq(unknown.ipv4, None)
}

///|
test "LAN alert decoders reject failed and incomplete fields" {
  for (selector, size) in [(17, 2), (18, 5), (19, 14)] {
    for
      (code, raw) in [
        (0, Bytes::make(size - 1, 0)),
        (0xd4, Bytes::make(size, 0)),
      ] {
      try {
        let response = lan_response(code, raw)
        match selector {
          17 => ignore(response.lan_alert_count())
          18 => ignore(response.lan_alert_type())
          _ => ignore(response.lan_alert_address())
        }
      } catch {
        _ => ()
      } noraise {
        _ => fail("failed or incomplete alert parameter accepted")
      }
    }
  }
}
