///|
fn threshold_declaration_record(
  access : Int32,
  flags : Byte,
  mask : Int32,
  event_type~ : Byte = 1,
) -> SdrRecord raise ProtocolError {
  let body : FixedArray[Byte] = FixedArray::make(43, 0)
  body[5] = flags
  body[6] = (0xf3 | (access << 2)).to_byte()
  body[8] = event_type
  body[9] = 0xff
  body[10] = 0xdf
  body[11] = 0xff
  body[12] = 0xaf
  body[13] = (0xc0 | mask).to_byte()
  body[14] = (0xc0 | (63 ^ mask)).to_byte()
  let stored_values : Array[Byte] = [0xef, 0x50, 0x44, 0x25, 0x80, 0x00]
  for index, byte_ in stored_values {
    body[31 + index] = byte_
  }
  body[42] = 0xc0
  decode_sdr_record(b"\x01\x00\x51\x01\x2b" + Bytes::from_array(body[:]))
}

///|
test "saved threshold declarations separate comparison fields, access and stored value" {
  let types : Array[SdrThresholdAccess] = [
    NoAccess,
    Readable,
    ReadableSettable,
    FixedUnreadable,
  ]
  let cases : Array[(SdrThresholdLevel, Bool, Byte)] = [
    (LowerNoncritical, true, 0),
    (LowerCritical, false, 0x80),
    (LowerNonrecoverable, true, 0x25),
    (UpperNoncritical, false, 0x44),
    (UpperCritical, true, 0x50),
    (UpperNonrecoverable, false, 0xef),
  ]
  let flags_list : Array[Byte] = [0xff, 0xef]
  for access, profile in types {
    for flags in flags_list {
      for mask in 0..<64 {
        guard threshold_declaration_record(access, flags, mask).stored_threshold_declarations()
          is Some(data) else {
          fail("expected Full threshold sensor declarations")
        }
        assert_eq(data.access, profile)
        assert_eq(data.initialization_raw, flags)
        assert_eq(
          (data.assertion_mask_raw, data.deassertion_mask_raw),
          (0xdfff, 0xafff),
        )
        assert_eq(data.access_mask_raw, 0xc0c0 | mask | ((63 ^ mask) << 8))
        assert_eq(data.thresholds_raw, b"\xef\x50\x44\x25\x80\x00")
        for index, row in cases {
          let (level, comparison, raw) = row
          let actual = data.threshold(level)
          let in_read_mask = ((mask >> index) & 1) == 1
          assert_eq(actual.comparison_status_declared, comparison)
          assert_eq(
            actual.readable_declared,
            (access == 1 || access == 2) && in_read_mask,
          )
          assert_eq(actual.settable_declared, access == 2 && !in_read_mask)
          assert_eq(actual.stored_raw, raw)
          let expected = match (access, flags, in_read_mask) {
            (3, _, true) => Some(StoredFixed(raw))
            (2, 0xff, false) => Some(StoredInitial(raw))
            _ => None
          }
          assert_eq(actual.value, expected)
        }
      }
    }
  }
}

///|
test "saved threshold declarations ignore other record types and reject malformed Full records" {
  assert_eq(
    threshold_declaration_record(3, 0xff, 0x3f, event_type=0x6f).stored_threshold_declarations(),
    None,
  )
  assert_eq(
    decode_sdr_record(b"\x00\x00\x51\x02\x00").stored_threshold_declarations(),
    None,
  )
  assert_eq(
    decode_sdr_record(b"\x00\x00\x51\xc0\x00").stored_threshold_declarations(),
    None,
  )
  try
    decode_sdr_record(b"\x00\x00\x51\x01\x00").stored_threshold_declarations()
  catch {
    ProtocolError(message) =>
      assert_eq(message, "truncated Full/Compact Sensor SDR")
  } noraise {
    _ => fail("malformed Full Sensor SDR accepted")
  }
}

///|
test "saved threshold declarations keep event directions separate from control and comparison" {
  let cases : Array[SdrThresholdLevel] = [
    LowerNoncritical, LowerCritical, LowerNonrecoverable,
    UpperNoncritical, UpperCritical, UpperNonrecoverable,
  ]
  let controls : Array[StoredThresholdEventControl] = [
    PerThresholdEvent, EntireSensorOnly, GlobalDisableOnly, NoEventMessages,
  ]
  let base = threshold_declaration_record(2, 0, 0)
  for mode, control in controls {
    for selected in 0..<12 {
      let data = base.data.to_array()
      data[6] = ((data[6].to_int() & 0xfc) | mode).to_byte()
      let assert_mask = 0xd000 | (1 << selected)
      let deassert_mask = 0xb000 | (1 << (selected ^ 1))
      data[9] = assert_mask.to_byte()
      data[10] = (assert_mask >> 8).to_byte()
      data[11] = deassert_mask.to_byte()
      data[12] = (deassert_mask >> 8).to_byte()
      let record = SdrRecord::{ record_id: base.record_id, record_type: base.record_type, data: Bytes::from_array(data), }
      guard record.stored_threshold_declarations() is Some(values) else {
        fail("expected threshold metadata")
      }
      assert_eq(values.event_control(), control)
      for index, level in cases {
        let projected = values.event_mask(level)
        assert_eq(projected.assert_going_low, index * 2 == selected)
        assert_eq(projected.assert_going_high, index * 2 + 1 == selected)
        assert_eq(projected.deassert_going_low, index * 2 + 1 == selected)
        assert_eq(projected.deassert_going_high, index * 2 == selected)
      }
    }
  }
}
