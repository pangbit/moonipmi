///|
test "LAN IPv4 selectors lengths revisions and raw values are preserved" {
  for
    (p, code, size) in [
      (LanIpv4Parameter::AddressSource, 4, 1),
      (Address, 3, 4),
      (SubnetMask, 6, 4),
      (MacAddress, 5, 6),
      (DefaultGatewayAddress, 12, 4),
      (DefaultGatewayMac, 13, 6),
      (BackupGatewayAddress, 14, 4),
      (BackupGatewayMac, 15, 6),
      (VlanId, 20, 2),
      (VlanPriority, 21, 1),
    ] {
    assert_eq(p.selector().to_int(), code)
    assert_eq(p.data_size(), size)
    assert_eq(
      lan_ipv4_request(14, p),
      Bytes::from_array([14, byte(code), 0, 0]),
    )
    for revision in [0, 0x11, 255] {
      let bytes : Array[Byte] = [byte(revision)]
      for i in 0..<size {
        bytes.push(byte(0xf0 + i))
      }
      let raw = Bytes::from_array(bytes)
      let field = Response::{ completion_code: 0, data: raw, }.lan_ipv4_parameter(
        p,
      )
      assert_eq(field.parameter, p)
      assert_eq(field.revision, revision)
      assert_eq(field.data, slice(raw, 1, raw.length()))
      assert_eq(field.raw, raw)
    }
  }
}

///|
test "LAN IPv4 decoders preserve extra bytes and reject incomplete or failed responses" {
  for
    p in [
      LanIpv4Parameter::AddressSource,
      Address,
      SubnetMask,
      MacAddress,
      DefaultGatewayAddress,
      DefaultGatewayMac,
      BackupGatewayAddress,
      BackupGatewayMac,
      VlanId,
      VlanPriority,
    ] {
    for n in [0, p.data_size()] {
      rejected(() => {
        ignore(
          Response::{ completion_code: 0, data: Bytes::make(n, 0), }.lan_ipv4_parameter(
            p,
          ),
        )
      })
    }
    let raw = Bytes::make(p.data_size() + 2, 0xaa)
    let field = Response::{ completion_code: 0, data: raw, }.lan_ipv4_parameter(
      p,
    )
    assert_eq(field.data, Bytes::make(p.data_size(), 0xaa))
    assert_eq(field.raw, raw)
    for code in [0x80, 0xc9, 0xcc, 0xd4] {
      rejected(() => {
        ignore(
          Response::{
            completion_code: code,
            data: Bytes::make(p.data_size() + 1, 0),
          }.lan_ipv4_parameter(p),
        )
      })
    }
  }
  for c in [1, 11, 12, 13, 14] {
    validate_lan_ipv4_channel(c)
  }
  for c in [-1, 0, 15, 256] {
    rejected(() => validate_lan_ipv4_channel(c))
  }
}
