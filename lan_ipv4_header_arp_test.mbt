///|
test "LAN IPv4 header masks preserve bit positions and response bytes" {
  let field = lan_response(0, b"\xfe\xff\x5f\xb7\xaa").lan_parameter(IpHeader)
  let header = field.ipv4_header()
  assert_eq(header.ttl, 255)
  assert_eq(header.flags, 0x40)
  assert_eq(header.precedence, 0xa0)
  assert_eq(header.type_of_service, 0x16)
  assert_eq(header.field, field)
  assert_eq(header.field.raw, b"\xfe\xff\x5f\xb7\xaa")
}

///|
test "LAN ARP enable bits are independent of each other and reserved bits" {
  for
    (flag, responses, gratuitous) in [
      (0xfc, false, false),
      (0xfd, false, true),
      (0xfe, true, false),
      (0xff, true, true),
    ] {
    let raw = Bytes::from_array([0x11, flag.to_byte()])
    let control = lan_response(0, raw).lan_parameter(ArpControl).arp_control()
    assert_eq(control.arp_responses_enabled, responses)
    assert_eq(control.gratuitous_arp_enabled, gratuitous)
    assert_eq(control.field.raw, raw)
  }
}

///|
test "LAN gratuitous ARP interval preserves half seconds and reference display value" {
  for
    (encoded, milliseconds, displayed_seconds) in [
      (0, 500, 0),
      (1, 1000, 1),
      (2, 1500, 1),
      (3, 2000, 2),
      (254, 127500, 127),
      (255, 128000, 128),
    ] {
    let raw = Bytes::from_array([0, encoded.to_byte(), 0xa5])
    let interval = lan_response(0, raw)
      .lan_parameter(GratuitousArpInterval)
      .gratuitous_arp_interval()
    assert_eq(interval.milliseconds, milliseconds)
    assert_eq(interval.ipmitool_print_seconds(), displayed_seconds)
    assert_eq(interval.field.raw, raw)
  }
}

///|
test "LAN header and ARP decoders reject other parameter kinds" {
  let field = lan_response(0, b"\x11\x00\x00\x00").lan_parameter(SetInProgress)
  try field.ipv4_header() catch {
    _ => ()
  } noraise {
    _ => fail("wrong parameter accepted as IPv4 header")
  }
  try field.arp_control() catch {
    _ => ()
  } noraise {
    _ => fail("wrong parameter accepted as ARP control")
  }
  try field.gratuitous_arp_interval() catch {
    _ => ()
  } noraise {
    _ => fail("wrong parameter accepted as gratuitous ARP interval")
  }
}
