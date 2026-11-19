///|
fn policy_response(code : Byte, data : Bytes) -> @moonipmi.Response raise {
  let wire : Array[Byte] = [0x81, 0x04, 0x7b, 0x20, 0, 6, code]
  wire.append(data.to_array())
  let mut sum = 0
  for b in wire[3:] {
    sum += b.to_int()
  }
  wire.push((-sum & 255).to_byte())
  @moonipmi.decode_response(Bytes::from_array(wire), 0, 6, 0)
}

///|
test "power restore support bits preserve reserved flags and extra response bytes" {
  for bit in 0..<8 {
    let raw = Bytes::from_array([(1 << bit).to_byte(), 0xa5])
    let policies = policy_response(0, raw).power_restore_policies()
    assert_eq(policies.always_off, bit == 0)
    assert_eq(policies.previous, bit == 1)
    assert_eq(policies.always_on, bit == 2)
    assert_eq(policies.raw, raw)
  }
  let none = policy_response(0, b"\x00").power_restore_policies()
  assert_eq(none.always_off || none.previous || none.always_on, false)
}

///|
test "power restore support rejects missing fields and unsuccessful completions" {
  for (code, data) in [(0, b""), (0xc1, b"\x07"), (0xd4, b"\x07")] {
    try policy_response(code.to_byte(), data).power_restore_policies() catch {
      _ => ()
    } noraise {
      _ => fail("missing or unsuccessful support bitmap accepted")
    }
  }
}

///|
test "power control action selectors match the reference" {
  let actions : Array[(@moonipmi.PowerControlAction, Int32)] = [
    (PowerDown, 0),
    (PowerUp, 1),
    (PowerCycle, 2),
    (HardReset, 3),
    (PulseDiag, 4),
    (AcpiSoft, 5),
  ]
  for (action, selector) in actions {
    assert_eq(action.selector().to_int(), selector)
  }
}
