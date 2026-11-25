///|
test "common sensor names preserve source and record type eligibility" {
  let types : Array[Byte] = [
    0x00, 0x05, 0x07, 0x09, 0x0c, 0x0d, 0x0f, 0x10, 0x12, 0x1d, 0x1e, 0x1f, 0x20,
    0x21, 0x22, 0x23, 0x25, 0x28, 0x2c, 0xc0,
  ]
  let head = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04"
  for kind in types {
    let compact = presence_sensor(kind, 0x6f)
    let full = { ..compact, record_type: 1, }
    let compact_only = kind == 0x07 || kind == 0x0d || kind == 0x25
    for offset in 0..<16 {
      let body = Bytes::from_array([
        kind,
        0x31,
        0xef,
        offset.to_byte(),
        0xff,
        0xff,
      ])
      guard decode_sel_record(head + body).event() is Some(event) else {
        fail("expected synthetic standard event")
      }
      assert_eq(
        compact.discrete_state_name(offset),
        event.discrete_description(),
      )
      assert_eq(
        full.discrete_state_name(offset),
        if compact_only {
          None
        } else {
          event.discrete_description()
        },
      )
    }
    assert_eq(compact.discrete_state_name(-1), None)
  }
}

///|
test "common sensor names do not overwrite the PSU compatibility wording" {
  let compact = presence_sensor(0x08, 0x6f)
  assert_eq(compact.discrete_state_name(0), Some("Presence detected"))
  assert_eq(compact.discrete_state_name(6), Some("Config Error"))
  assert_eq(compact.discrete_state_name(8), None)
  let bytes = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04\x08\x31\x6f\x06\xff\xff"
  guard decode_sel_record(bytes).event() is Some(event) else {
    fail("expected synthetic PSU event")
  }
  assert_eq(event.discrete_description(), Some("PSU configuration error"))
}
