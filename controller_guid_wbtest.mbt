///|
test "controller GUID preserves all bytes without inferring its origin or format" {
  for raw in [
    b"\x82\x81\x43\x99\x05\x06\x07\x08\x09\xa0\xab\xcd\xba\x0e\xea\xff",
    Bytes::make(16, 0),
    Bytes::make(16, 0xff),
  ] {
    let result = Response::{ completion_code: 0, data: raw, }
    assert_eq(result.controller_guid().raw, raw)
    assert_eq(result.system_guid(), result.device_guid())
    assert_eq(result.system_guid().raw, raw)
  }
}

///|
test "controller and system GUID keep strict lengths and separate failures" {
  for n in [0, 15, 17] {
    let result = Response::{ completion_code: 0, data: Bytes::make(n, 0), }
    try result.controller_guid() catch {
      ProtocolError(message) => assert_eq(message, "Get Device GUID payload must contain 16 bytes")
    } noraise {
      _ => fail("invalid Device GUID payload accepted")
    }
    try result.system_guid() catch {
      ProtocolError(message) => assert_eq(message, "Get System GUID payload must contain 16 bytes")
    } noraise {
      _ => fail("invalid System GUID payload accepted")
    }
    try result.device_guid() catch {
      ProtocolError(message) => assert_eq(message, "Device GUID must contain 16 bytes")
    } noraise {
      _ => fail("invalid legacy GUID payload accepted")
    }
  }
  let failure = Response::{ completion_code: 0xc1, data: Bytes::make(16, 0), }
  try failure.controller_guid() catch {
    ProtocolError(message) => assert_eq(message, "Get Device GUID failed (completion code 193)")
  } noraise {
    _ => fail("unsuccessful Device GUID payload accepted")
  }
  try failure.system_guid() catch {
    ProtocolError(message) => assert_eq(message, "Get System GUID failed (completion code 193)")
  } noraise {
    _ => fail("unsuccessful System GUID payload accepted")
  }
}
