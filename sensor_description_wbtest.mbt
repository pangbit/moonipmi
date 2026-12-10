///|
test "common sensor names preserve source and record type eligibility" {
  let types : Array[Byte] = [
    0x00, 0x05, 0x07, 0x09, 0x0c, 0x0d, 0x0f, 0x10, 0x12, 0x13, 0x14, 0x1b, 0x1d,
    0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x27, 0x28, 0x29, 0x2c, 0xc0,
  ]
  let head = b"\x10\x00\x02\x00\x00\x00\x20\x20\x00\x04"
  for kind in types {
    let compact = presence_sensor(kind, 0x6f)
    let full = { ..compact, record_type: 1, }
    let full_non_analog = { ..full, analog_format: 3, }
    let requires_non_analog = kind == 0x07 || kind == 0x0d || kind == 0x25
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
        if requires_non_analog {
          None
        } else {
          event.discrete_description()
        },
      )
      assert_eq(
        full_non_analog.discrete_state_name(offset),
        event.discrete_description(),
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

///|
test "platform sensor states preserve direction, reserved offsets and raw context" {
  let families : Array[(Byte, Array[String])] = [
    (
      0x13,
      [
        "Front-panel diagnostic NMI", "Bus access timed out", "I/O channel check NMI",
        "Software-generated NMI", "PCI parity error (PERR)", "PCI system error (SERR)",
        "EISA fail-safe timed out", "Correctable bus error", "Uncorrectable bus error",
        "Fatal NMI", "Fatal bus error", "Bus running in a degraded state",
      ],
    ),
    (
      0x14,
      [
        "Power button pressed", "Sleep button pressed", "Reset button pressed", "FRU latch open",
        "FRU service requested",
      ],
    ),
    (0x1b, ["Cable or interconnect connected", "Cable or interconnect configuration error"]),
    (0x24, [
      "Platform generated a page", "Platform generated a LAN alert",
      "Platform Event Trap generated (PET)", "Platform generated an OEM SNMP trap",
    ]),
    (0x27, ["LAN heartbeat loss reported", "LAN heartbeat reported"]),
    (
      0x29,
      [
        "Low battery (predictive failure)", "Battery failure", "Battery presence detected",
      ],
    ),
  ]
  for family in families {
    let (sensor, labels) = family
    for offset in 0..<16 {
      for typ in [0x6f, 0xef] {
        let header = (0xa0 | offset).to_byte()
        let event = system_report(sensor, 4, typ.to_byte(), header, 0x25)
        assert_eq(event.discrete_description(), labels.get(offset))
        assert_eq(event.deassertion, typ == 0xef)
        assert_eq(event.event_data, Bytes::from_array([header, 0x25, 0xaa]))
        assert_eq(event.psu_configuration_issue(), None)
        assert_eq(event.fru_state_context(), None)
      }
    }
    assert_eq(system_report(sensor, 3, 0x6f, 0, 1).discrete_description(), None)
    assert_eq(system_report(sensor, 4, 0x79, 0, 1).discrete_description(), None)
  }
}
