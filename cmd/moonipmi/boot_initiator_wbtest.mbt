///|
fn initiator_fixture(
  data : Bytes,
  reported~ : Byte = 6,
) -> @ipmi.BootParameter raise {
  let wire : Array[Byte] = [0x81, 0x04, 0x7b, 0x20, 0, 9, 0, 0xff, reported]
  wire.append(data.to_array())
  let mut sum = 0
  for byte in wire[3:] {
    sum += byte.to_int()
  }
  wire.push((-sum & 255).to_byte())
  @ipmi.decode_response(Bytes::from_array(wire), 0, 9, 0).boot_parameter()
}

///|
test "boot initiator output preserves unsigned fields, raw and reference time boundaries" {
  let parameter = initiator_fixture(
    b"\xfe\xef\xcd\xab\x89\xff\xff\xff\xff\xaa",
    reported=0x86,
  )
  assert_eq(
    boot_parameter_text(parameter, 6),
    b"Boot parameter version: 255\nBoot parameter 6 is invalid/locked\nBoot parameter data: feefcdab89ffffffffaa\n Boot Initiator Info :\n    Channel Number : 14\n    Session Id     : 89ABCDEFh\n    Timestamp      : Unspecified\n",
  )
  for
    (stamp, text) in [
      (0U, b"S+ 00:00:00"),
      (86399U, b"S+ 23:59:59"),
      (86400U, b"S+ 70/002 00:00:00"),
      (0x1fffffffU, b"S+ 87/005 18:48:31"),
      (0xffffffffU, b"Unspecified"),
    ] {
    assert_eq(boot_timestamp(stamp), text)
  }
}

///|
test "boot initiator requires nine data bytes and its reported layout" {
  for length in 0..<9 {
    let parameter = initiator_fixture(Bytes::make(length, 0))
    let result = Ok(boot_parameter_text(parameter, 6)) catch {
      error => Err(error)
    }
    guard result is Err(_) else { fail("short Boot Initiator Info accepted") }
  }
  let parameter = initiator_fixture(Bytes::make(9, 0), reported=5)
  let result = Ok(boot_parameter_text(parameter, 6)) catch {
    error => Err(error)
  }
  guard result is Err(_) else {
    fail("another boot layout accepted as initiator")
  }
}
