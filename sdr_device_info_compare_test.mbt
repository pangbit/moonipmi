///|
/// Decode a saved, successful Get Device SDR Info (04/20) reply through the public SDK.
fn saved_device_info(
  payload : Bytes,
  scope : @moonipmi.DeviceSdrCount,
) -> @moonipmi.DeviceSdrInfo raise {
  let wire : Array[Byte] = [0x81, 0x14, 0x6b, 0x20, 0, 0x20, 0]
  wire.append(payload.to_array())
  let mut sum = 0
  for byte in wire[3:] {
    sum += byte.to_int()
  }
  wire.push((-sum & 255).to_byte())
  @moonipmi.decode_response(Bytes::from_array(wire), 0x04, 0x20, 0).device_sdr_info(
    scope,
  )
}

///|
test "saved Device SDR indicators and counts vary independently" {
  let first = saved_device_info(b"\x04\x81\xff\xff\xff\xff", DeviceRecords)
  let second = saved_device_info(b"\x05\x81\xff\xff\xff\xff", DeviceRecords)
  let third = saved_device_info(b"\x05\x81\x00\x00\x00\x00", DeviceRecords)
  let same = first.compare(second, same_device_and_lun=true)
  assert_eq(same.scope, DeviceRecords)
  assert_eq((same.before_count, same.after_count), (4, 5))
  assert_eq(same.indicator, Same(0xffffffff))
  let different = second.compare(third, same_device_and_lun=true)
  assert_eq((different.before_count, different.after_count), (5, 5))
  assert_eq(different.indicator, Different(before=0xffffffff, after=0))
}

///|
test "saved Device SDR comparison preserves missing indicators on either side" {
  let dynamic = saved_device_info(b"\x05\x81\x00\x00\x00\x00", LocalLunSensors)
  let fixed = saved_device_info(b"\x03\x01", LocalLunSensors)
  let result = dynamic.compare(fixed, same_device_and_lun=true)
  assert_eq(result.scope, LocalLunSensors)
  assert_eq((result.before_count, result.after_count), (5, 3))
  assert_eq(result.indicator, Missing(before=Some(0), after=None))
  assert_eq(
    fixed.compare(dynamic, same_device_and_lun=true).indicator,
    Missing(before=None, after=Some(0)),
  )
  assert_eq(
    fixed.compare(fixed, same_device_and_lun=true).indicator,
    Missing(before=None, after=None),
  )
}

///|
test "saved Device SDR comparison requires declared source and matching count scopes" {
  let payload = b"\x04\x01"
  let sensors = saved_device_info(payload, LocalLunSensors)
  let records = saved_device_info(payload, DeviceRecords)
  for
    (other, declared, expected) in [
      (
        sensors, false, "declare that both Device SDR Info reports are from the same device and LUN",
      ),
      (records, true, "Device SDR Info reports use different count scopes"),
    ] {
    try sensors.compare(other, same_device_and_lun=declared) catch {
      @moonipmi.ProtocolError(reason) => assert_eq(reason, expected)
    } noraise {
      _ => fail("unexpected comparison")
    }
  }
}
