///|
test "chassis capability optional bridge and restart cause are typed" {
  let c = Response::{ completion_code: 0, data: b"\x0f\x20\x22\x24\x26\x28", }.chassis_capabilities()
  assert_eq(c.flags, 15)
  assert_eq(c.fru_address, 32)
  assert_eq(c.bridge_address, Some(40))
  assert_eq(
    Response::{ completion_code: 0, data: b"\x00\x20\x22\x24\x26", }.chassis_capabilities().bridge_address,
    None,
  )
  let cause = Response::{ completion_code: 0, data: b"\x04\x01", }.restart_cause()
  assert_eq(cause.cause, 4)
  assert_eq(cause.channel, 1)
  assert_eq(cause.description(), Some("watchdog expired"))
  assert_eq(RestartCause::{ cause: 15, channel: 0, }.description(), None)
  for size in [0, 4, 7] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: Bytes::make(size, 0), }.chassis_capabilities(),
      )
    })
  }
  for size in [0, 1, 3] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: Bytes::make(size, 0), }.restart_cause(),
      )
    })
  }
  rejected(() => {
    ignore(
      Response::{ completion_code: 0xc1, data: b"\x00\x00", }.restart_cause(),
    )
  })
}

///|
test "FRU size is bytes regardless of access unit and response lengths are strict" {
  let b = Response::{ completion_code: 0, data: b"\x00\x01\x00", }.fru_info()
  let w = Response::{ completion_code: 0, data: b"\x00\x01\x01", }.fru_info()
  assert_eq(b.size_bytes, 256)
  assert_eq(w.size_bytes, 256)
  assert_eq(w.word_access, true)
  for data in [b"", b"\x00\x01", b"\x00\x01\x02", b"\x00\x01\x01\x00"] {
    rejected(() => ignore(Response::{ completion_code: 0, data, }.fru_info()))
  }
}

///|
test "SEL standard events preserve raw fields and timestamp sentinels" {
  let raw = b"\x01\x00\x02\x00\xf1\x53\x65\x20\x00\x04\x01\x30\x81\x09\x00\x00"
  let record = decode_sel_record(raw)
  assert_eq(record.raw, raw)
  guard record.event() is Some(event) else { fail("missing event") }
  assert_eq(event.timestamp, 0x6553f100U)
  assert_eq(event.generator_id, 0x20)
  assert_eq(event.sensor_number, 0x30)
  assert_eq(event.deassertion, true)
  assert_eq(event.threshold_description(), Some("Upper Critical going high"))
  assert_eq(SelEvent::{ ..event, revision: 3, }.threshold_description(), None)
  assert_eq(
    SelEvent::{ ..event, event_type: 0x6f, }.threshold_description(),
    None,
  )
  assert_eq(sel_time(0xffffffffU), Unspecified)
  assert_eq(sel_time(0U), Relative(0U))
  assert_eq(sel_time(0x1fffffffU), Relative(0x1fffffffU))
  assert_eq(sel_time(0x20000000U), UnixSeconds(0x20000000U))
  for kind in [0x03, 0xc0, 0xdf, 0xe0, 0xff] {
    let data = raw.to_array()
    data[2] = byte(kind)
    let unknown = decode_sel_record(Bytes::from_array(data))
    assert_eq(unknown.event(), None)
    assert_eq(unknown.record_type, kind)
    assert_eq(unknown.raw.length(), 16)
  }
  for size in [0, 15, 17] {
    rejected(() => ignore(decode_sel_record(Bytes::make(size, 0))))
  }
}

///|
test "SEL info preserves unknown versions and validates length and completion code" {
  let info = Response::{
    completion_code: 0,
    data: b"\x51\x03\x00\xff\xff\xff\xff\xff\xff\x00\x00\x00\x00\x82",
  }.sel_info()
  assert_eq(info.entries, 3)
  assert_eq(info.last_addition, 0xffffffffU)
  assert_eq(info.operations, 0x82)
  let v2 = Response::{
    completion_code: 0,
    data: b"\x02\x03\x00\xff\xff\xff\xff\xff\xff\x00\x00\x00\x00\x82",
  }.sel_info()
  assert_eq(v2.version, 2)
  assert_eq(v2.entries, info.entries)
  for version in [0, 0x50, 0x51, 0x02, 0xff] {
    let data = Bytes::from_array([byte(version)]) +
      b"\x03\x00\xff\xff\xff\xff\xff\xff\x00\x00\x00\x00\x82"
    let result = Response::{ completion_code: 0, data, }.sel_info()
    assert_eq(result.version, version)
    assert_eq(result.entries, info.entries)
    assert_eq(result.last_addition, info.last_addition)
  }
  for size in [0, 13, 15] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: Bytes::make(size, 0), }.sel_info(),
      )
    })
  }
  rejected(() => {
    ignore(Response::{ completion_code: 0xc1, data: b"", }.sel_info())
  })
}

///|
test "SEL allocation info retains units and validates the complete response" {
  let allocation = Response::{
    completion_code: 0,
    data: b"\x01\x02\x03\x00\x04\x00\x05\x00\x06",
  }.sel_allocation_info()
  assert_eq(allocation.alloc_units, 513)
  assert_eq(allocation.alloc_unit_size, 3)
  assert_eq(allocation.free_units, 4)
  assert_eq(allocation.largest_free_block, 5)
  assert_eq(allocation.max_record_size, 6)
  for size in [0, 8, 10] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: Bytes::make(size, 0), }.sel_allocation_info(),
      )
    })
  }
  rejected(() => {
    ignore(
      Response::{ completion_code: 0xc1, data: Bytes::make(9, 0), }.sel_allocation_info(),
    )
  })
}

///|
test "SEL clock time decodes four little-endian bytes and rejects failed reads" {
  let stamp = Response::{ completion_code: 0, data: b"\x00\xf1\x53\x65", }.sel_clock_time()
  assert_eq(stamp, 1700000000U)
  assert_eq(sel_time(stamp), UnixSeconds(1700000000U))
  let unspecified = Response::{ completion_code: 0, data: b"\xff\xff\xff\xff", }.sel_clock_time()
  assert_eq(sel_time(unspecified), Unspecified)
  for size in [0, 3, 5] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: Bytes::make(size, 0), }.sel_clock_time(),
      )
    })
  }
  rejected(() => {
    ignore(Response::{ completion_code: 0xc1, data: b"", }.sel_clock_time())
  })
}

///|
test "SEL sensor-specific descriptions stay within defined Physical Security offsets" {
  let event : SelEvent = {
    timestamp: 0,
    generator_id: 0x20,
    revision: 4,
    sensor_type: 5,
    sensor_number: 0x3a,
    event_type: 0x6f,
    deassertion: false,
    event_data: b"\x00\x00\x00",
  }
  for
    (offset, name) in [
      (0, "General Chassis intrusion"),
      (1, "Drive Bay intrusion"),
      (2, "I/O Card area intrusion"),
      (3, "Processor area intrusion"),
      (4, "System unplugged from LAN"),
      (5, "Unauthorized dock"),
      (6, "FAN area intrusion"),
    ] {
    let current = SelEvent::{
      ..event,
      event_data: Bytes::from_array([byte(offset), 0, 0]),
    }
    assert_eq(current.discrete_description(), Some(name))
  }
  assert_eq(SelEvent::{ ..event, revision: 3, }.discrete_description(), None)
  assert_eq(
    SelEvent::{ ..event, sensor_type: 0xff, }.discrete_description(),
    None,
  )
  assert_eq(SelEvent::{ ..event, event_type: 1, }.discrete_description(), None)
  assert_eq(
    SelEvent::{ ..event, event_data: b"\x07\x00\x00", }.discrete_description(),
    None,
  )
}

///|
test "SEL and SDR decode only defined generic discrete offsets" {
  let sensor = full_sensor_test()
  let event : SelEvent = {
    timestamp: 0,
    generator_id: 0x20,
    revision: 4,
    sensor_type: 8,
    sensor_number: 0x31,
    event_type: 2,
    deassertion: true,
    event_data: b"\x00\x00\x00",
  }
  for i, limit in [3, 2, 2, 2, 2, 9, 2, 2, 9, 8, 4] {
    let event_type = i + 2
    let candidate = { ..sensor, event_type, }
    for offset in 0..<16 {
      let record = SelEvent::{
        ..event,
        event_type,
        event_data: Bytes::from_array([byte(0x80 | offset), 0x25, 0x09]),
      }
      let text = record.discrete_description()
      assert_eq(text is Some(_), offset < limit)
      assert_eq(candidate.discrete_state_name(offset), text)
      assert_eq(
        SelEvent::{ ..record, revision: 3, }.discrete_description(),
        None,
      )
    }
    assert_eq(candidate.discrete_state_name(-1), None)
  }
  for
    (event_type, offset, expected) in [
      (2, 2, "Usage: busy"),
      (3, 1, "State: active"),
      (4, 0, "Failure prediction: clear"),
      (5, 0, "Below or at limit"),
      (6, 1, "Below performance target"),
      (7, 5, "Severity: unrecoverable to critical"),
      (8, 1, "Device Present"),
      (9, 0, "Device Disabled"),
      (10, 6, "Operation: degraded"),
      (11, 6, "Redundancy: degraded from fully redundant"),
      (12, 3, "ACPI D3"),
    ] {
    let record = SelEvent::{
      ..event,
      event_type,
      event_data: Bytes::from_array([byte(offset), 0, 0]),
    }
    assert_eq(record.discrete_description(), Some(expected))
  }
  for event_type in [0, 1, 13, 0x70, 0x7f] {
    assert_eq(SelEvent::{ ..event, event_type, }.discrete_description(), None)
  }
}

///|
test "SEL and SDR distinguish degraded redundancy after a non-redundant state" {
  let row = decode_sel_record(
    b"\x22\x00\x02\x00\xf1\x53\x65\x20\x00\x04\x08\x31\x0b\x07\xff\xff",
  )
  let expected = Some("Redundancy: degraded from non-redundant")
  assert_eq(row.event().unwrap().discrete_description(), expected)
  let sensor = { ..full_sensor_test(), event_type: 0x0b, }
  assert_eq(sensor.discrete_state_name(7), expected)
}

///|
test "SEL PSU events separate state from opaque configuration detail" {
  let event : SelEvent = {
    timestamp: 0,
    generator_id: 0x20,
    revision: 4,
    sensor_type: 8,
    sensor_number: 0x31,
    event_type: 0x6f,
    deassertion: false,
    event_data: b"\x00\x00\x00",
  }
  for
    offset, expected in [
      "PSU presence detected", "PSU failure detected", "PSU failure predicted", "PSU input lost",
      "PSU input lost or out of range", "PSU input present but out of range", "PSU configuration error",
      "PSU standby (inactive)",
    ] {
    let plain = SelEvent::{
      ..event,
      event_data: Bytes::from_array([byte(offset), 0, 0]),
    }
    let mixed = SelEvent::{
      ..event,
      event_data: Bytes::from_array([byte(0xc0 | offset), 0x1b, 0xa5]),
      deassertion: true,
    }
    assert_eq(plain.discrete_description(), Some(expected))
    assert_eq(mixed.discrete_description(), Some(expected))
    assert_eq(mixed.event_data[2], 0xa5)
  }
  for offset in 8..<16 {
    assert_eq(
      SelEvent::{
        ..event,
        event_data: Bytes::from_array([byte(offset), 0, 0]),
      }.discrete_description(),
      None,
    )
  }
  assert_eq(SelEvent::{ ..event, revision: 3, }.discrete_description(), None)
  assert_eq(
    SelEvent::{ ..event, sensor_type: 0x09, }.discrete_description(),
    Some("Power unit powered off or down"),
  )
  // The reserved sensor type has no sensor-specific state description.
  assert_eq(SelEvent::{ ..event, sensor_type: 0x00, }.discrete_description(), None)
}

///|
test "SEL PSU configuration qualifiers require a standard extension marker" {
  let event : SelEvent = {
    timestamp: 0,
    generator_id: 0x20,
    revision: 4,
    sensor_type: 8,
    sensor_number: 0x31,
    event_type: 0x6f,
    deassertion: true,
    event_data: b"\x36\xff\x00",
  }
  for
    offset, expected in [
      VendorMismatch, RevisionMismatch, AssociatedProcessorMissing,
      CapacityMismatch, VoltageMismatch,
    ] {
    for byte2_flags in [0, 0x40, 0x80, 0xc0] {
      let known = SelEvent::{
        ..event,
        event_data: Bytes::from_array([byte(byte2_flags | 0x36), 0xff, byte(offset)]),
      }
      assert_eq(known.psu_configuration_issue(), Some(expected))
      assert_eq(known.discrete_description(), Some("PSU configuration error"))
    }
  }
  for data in [
    b"\x06\xff\x03", // unspecified
    b"\x16\xff\x03", // reserved marker
    b"\x26\xff\x03", // OEM marker, same numeric payload
    b"\x36\xff\x13", // reserved high nibble
    b"\x36\xff\x05", // undefined subcode
    b"\x36\xff\xff", // unspecified payload
    b"\x37\xff\x03", // non-configuration offset
    b"\x36\xff",     // malformed body
  ] {
    assert_eq(SelEvent::{ ..event, event_data: data, }.psu_configuration_issue(), None)
  }
  assert_eq(SelEvent::{ ..event, revision: 3, }.psu_configuration_issue(), None)
  assert_eq(SelEvent::{ ..event, sensor_type: 9, }.psu_configuration_issue(), None)
  assert_eq(SelEvent::{ ..event, event_type: 0x0a, }.psu_configuration_issue(), None)
}

///|
test "SEL threshold samples require both standard tags in the right order" {
  let event : SelEvent = {
    timestamp: 0,
    generator_id: 0x20,
    revision: 4,
    sensor_type: 1,
    sensor_number: 0x31,
    event_type: 1,
    deassertion: false,
    event_data: b"\x59\xff\x00",
  }
  assert_eq(
    event.threshold_samples(),
    Some(SelThresholdSamples::{ trigger_reading: 0xff, trigger_threshold: Some(0), }),
  )
  for data in [b"\x49\x00\x7c", b"\x69\x00\x7c", b"\x79\x00\x7c"] {
    assert_eq(
      SelEvent::{ ..event, event_data: data, }.threshold_samples(),
      Some(SelThresholdSamples::{ trigger_reading: 0, trigger_threshold: None, }),
    )
  }
  for data in [
    b"\x09\x01\x7c", // neither tag
    b"\x19\x01\x7c", // threshold tag without a reading
    b"\x99\x01\x7c", // OEM reading tag
    b"\xd9\x01\x7c", // extension in place of a reading
    b"\x5c\x01\x7c", // undefined threshold offset
    b"\x59\x01",     // malformed
  ] {
    assert_eq(SelEvent::{ ..event, event_data: data, }.threshold_samples(), None)
  }
  assert_eq(SelEvent::{ ..event, revision: 3, }.threshold_samples(), None)
  assert_eq(SelEvent::{ ..event, event_type: 2, }.threshold_samples(), None)
  assert_eq(SelEvent::{ ..event, deassertion: true, }.threshold_samples(), event.threshold_samples())
}

///|
test "SEL generic context needs explicit tags and defined offsets" {
  let event : SelEvent = {
    timestamp: 0,
    generator_id: 0x20,
    revision: 4,
    sensor_type: 8,
    sensor_number: 0x31,
    event_type: 0x0b,
    deassertion: true,
    event_data: b"\x46\x20\xa5",
  }
  assert_eq(
    event.generic_context(),
    Some(SelGenericEventContext::{
      severity: Some("Severity: rose to critical"),
      previous_state: Some("Redundancy: full"),
    }),
  )
  assert_eq(
    SelEvent::{ ..event, event_data: b"\x46\xf2\xff", }.generic_context(),
    Some(SelGenericEventContext::{ severity: None, previous_state: Some("Redundancy: partial"), }),
  )
  assert_eq(
    SelEvent::{ ..event, event_data: b"\x46\x7f\xff", }.generic_context(),
    Some(SelGenericEventContext::{ severity: Some("Severity: monitor"), previous_state: None, }),
  )
  for data in [
    b"\x06\x20\xff", // unspecified
    b"\x86\x20\xff", // OEM context
    b"\xc6\x20\xff", // not the standard context
    b"\x46\x9e\xff", // both offsets reserved
    b"\x46\xff\xff", // both unspecified
    b"\x48\x20\xff", // undefined current state
    b"\x46\x20",     // malformed
  ] {
    assert_eq(SelEvent::{ ..event, event_data: data, }.generic_context(), None)
  }
  for event_type in [1, 0x0d, 0x6f, 0x70] {
    assert_eq(SelEvent::{ ..event, event_type, }.generic_context(), None)
  }
  assert_eq(SelEvent::{ ..event, revision: 3, }.generic_context(), None)
}
