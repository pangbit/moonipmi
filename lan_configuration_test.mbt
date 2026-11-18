///|
fn lan_response(
  code : Int32,
  data : Bytes,
) -> @moonipmi.Response raise @moonipmi.ProtocolError {
  let wire : Array[Byte] = [0x81, 0x34, 0x4b, 0x20, 0, 2, code.to_byte()]
  wire.append(data.to_array())
  let mut sum = 0
  for b in wire[3:] {
    sum += b.to_int()
  }
  wire.push((-sum & 255).to_byte())
  @moonipmi.decode_response(Bytes::from_array(wire), 12, 2, 0)
}

///|
test "LAN print parameter layouts preserve revisions and complete bytes" {
  let cases : Array[(@moonipmi.LanParameter, Int32, Int32)] = [
    (SetInProgress, 0, 1),
    (AuthenticationSupport, 1, 1),
    (AuthenticationEnables, 2, 5),
    (Address, 3, 4),
    (AddressSource, 4, 1),
    (MacAddress, 5, 6),
    (SubnetMask, 6, 4),
    (IpHeader, 7, 3),
    (ArpControl, 10, 1),
    (GratuitousArpInterval, 11, 1),
    (DefaultGatewayAddress, 12, 4),
    (DefaultGatewayMac, 13, 6),
    (BackupGatewayAddress, 14, 4),
    (BackupGatewayMac, 15, 6),
    (SnmpCommunity, 16, 18),
    (VlanId, 20, 2),
    (VlanPriority, 21, 1),
    (CipherSuiteCount, 22, 1),
    (CipherSuites, 23, 1),
    (CipherPrivileges, 24, 9),
    (BadPasswordThreshold, 26, 6),
  ]
  for (parameter, selector, size) in cases {
    assert_eq(parameter.selector().to_int(), selector)
    for revision in [0, 0x11, 255] {
      for extra in [0, 2] {
        let data = Bytes::make(size + extra, 0xa5)
        let raw = Bytes::from_array([revision.to_byte()]) + data
        let field = lan_response(0, raw).lan_parameter(parameter)
        assert_eq(field.parameter, parameter)
        assert_eq(field.revision, revision)
        assert_eq(field.data, data)
        assert_eq(field.raw, raw)
      }
    }
    for n in [0, size] {
      try lan_response(0, Bytes::make(n, 0)).lan_parameter(parameter) catch {
        _ => ()
      } noraise {
        _ => fail("incomplete LAN parameter accepted")
      }
    }
    for code in [0x80, 0xc9, 0xcc, 0xd4] {
      try
        lan_response(code, Bytes::make(size + 1, 0)).lan_parameter(parameter)
      catch {
        _ => ()
      } noraise {
        _ => fail("failed LAN parameter accepted")
      }
    }
  }
}
