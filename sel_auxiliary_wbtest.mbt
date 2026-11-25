///|
test "auxiliary status MCA distinguishes zero, full unsigned count and absent" {
  for (data, count) in [
    (b"\x00\x00\x00\x20\x00\x00\x00\x00", Some(0U)),
    (b"\x00\x00\x00\x20\xfe\xff\xff\xff", Some(0xfffffffeU)),
    (b"\x00\x00\x00\x20\xff\xff\xff\xff", None),
  ] {
    let reply = Response::{ completion_code: 0, data }.sel_auxiliary_status(MachineCheckLog)
    assert_eq(reply.log, MachineCheckLog)
    assert_eq(reply.last_addition, 0x20000000U)
    assert_eq(reply.detail, MachineCheckCount(count))
    assert_eq(reply.raw, data)
  }
}

///|
test "auxiliary status keeps the selected OEM layouts opaque" {
  let data = b"\xff\xff\xff\xff\x56\x34\x12\x00\x11\x22\x33\x44\x55\xfe\xff"
  for log in [OemLogOne, OemLogTwo] {
    let reply = Response::{ completion_code: 0, data }.sel_auxiliary_status(log)
    assert_eq(reply.log, log)
    assert_eq(sel_time(reply.last_addition), Unspecified)
    assert_eq(reply.detail, OemAuxiliaryStatus(0x123456U, b"\x00\x11\x22\x33\x44\x55\xfe\xff"))
    assert_eq(reply.raw, data)
  }
}

///|
test "auxiliary status rejects other lengths and keeps completion errors" {
  for (log, data, message) in [
    (MachineCheckLog, b"", "MCA Auxiliary Log Status payload must contain 8 bytes"),
    (MachineCheckLog, b"\x00\x00\x00\x00\x00\x00\x00\x00\x00", "MCA Auxiliary Log Status payload must contain 8 bytes"),
    (OemLogOne, b"\x00\x00\x00\x00\x00\x00\x00\x00", "OEM Auxiliary Log Status payload must contain 15 bytes"),
  ] {
    try Response::{ completion_code: 0, data }.sel_auxiliary_status(log) catch {
      ProtocolError(actual) => assert_eq(actual, message)
    } noraise {
      _ => fail("auxiliary response size mismatch was not rejected")
    }
  }
  try Response::{ completion_code: 0xc1, data: b"" }.sel_auxiliary_status(OemLogTwo) catch {
    ProtocolError(message) => assert_eq(message, "Get Auxiliary Log Status failed (completion code 193)")
  } noraise {
    _ => fail("auxiliary completion was not preserved")
  }
}
