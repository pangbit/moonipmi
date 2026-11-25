///|
fn saved_threshold_record(capabilities : Byte, compact~ : Bool = false, kind~ : Byte = 1) -> Bytes {
  let row = saved_reading_record(compact~, event_type=kind).to_array()
  row[11] = capabilities
  Bytes::from_array(row)
}

///|
test "saved threshold replies retain declared mode and six independently readable values" {
  let bytes : Array[Byte] = [0, 0x10, 0x20, 0x30, 0x40, 0xff]
  let levels : Array[SdrThresholdLevel] = [
    LowerNoncritical, LowerCritical, LowerNonrecoverable,
    UpperNoncritical, UpperCritical, UpperNonrecoverable,
  ]
  let modes : Array[SdrThresholdAccess] = [NoAccess, Readable, ReadableSettable, FixedUnreadable]
  for i, mode in modes {
    let flags = (0xf3 | (i << 2)).to_byte()
    for mask in 0..<256 {
      let payload = Bytes::from_array([mask.to_byte()]) + Bytes::from_array(bytes)
      let observed = decode_saved_sensor_thresholds(
        saved_threshold_record(flags, compact=i % 2 == 1),
        b"\x10\x27\x34",
        b"\x14\x27\x00" + payload,
      )
      assert_eq((observed.record_id, observed.sensor_number), (0x99, 0x34))
      assert_eq((observed.declared_access, observed.capabilities_raw), (mode, flags))
      assert_eq(observed.reported.readable_mask, mask)
      for j, level in levels {
        let reported = (mask & (1 << j)) != 0
        assert_eq(observed.reported.reported_raw(level), if reported { Some(bytes[j]) } else { None })
      }
    }
  }
}

///|
test "saved threshold replies reject wrong sensor records and incomplete logical messages" {
  let sdr = saved_threshold_record(4)
  let request = b"\x10\x27\x34"
  let reply = b"\x14\x27\x00\x15\x00\x01\x02\x03\x04\x05"
  for row in [
    (sdr + sdr, request, reply, "SDR record length mismatch"),
    (saved_threshold_record(4, kind=0x6f), request, reply, "saved Get Sensor Thresholds requires a Full or Compact threshold SDR"),
    (saved_reading_record(owner=0x22), request, reply, "unsupported sensor owner/channel/LUN; bridging is not implemented"),
    (saved_reading_record(compact=true, sharing=2), request, reply, "shared Compact Sensor expansion is not implemented"),
    (sdr, b"\x10\x27\xff", reply, "expected a saved direct LUN-0 Get Sensor Thresholds request"),
    (sdr, b"\x10\x2d\x34", reply, "expected a saved direct LUN-0 Get Sensor Thresholds request"),
    (sdr, b"\x10\x27\x35", reply, "saved Get Sensor Thresholds number does not match the SDR"),
    (sdr, request, b"\x15\x27\x00", "saved Get Sensor Thresholds reply header does not match"),
    (sdr, request, b"\x14\x27\xc1", "Get Sensor Thresholds failed (completion code 193)"),
    (sdr, request, b"\x14\x27\x00\x15", "Get Sensor Thresholds payload must contain 7 bytes"),
    (sdr, request, reply + b"\x00", "saved Get Sensor Thresholds reply exceeds ten bytes"),
  ] {
    let (record, sent, response, expected) = row
    try decode_saved_sensor_thresholds(record, sent, response) catch {
      ProtocolError(message) => assert_eq(message, expected)
    } noraise {
      _ => fail("mismatched saved threshold settings accepted")
    }
  }
}
