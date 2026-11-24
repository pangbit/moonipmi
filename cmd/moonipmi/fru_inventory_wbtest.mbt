///|
fn asset_test_locator(
  id : Byte,
  name : Bytes,
  address~ : Byte = 0x20,
  flags~ : Byte = 0x80,
  channel~ : Byte = 0,
  kind~ : Byte = 0x10,
  modifier~ : Byte = 0,
) -> @ipmi.SdrRecord raise {
  let data : Array[Byte] = [
    1,
    0,
    0x51,
    0x11,
    (11 + name.length()).to_byte(),
    address,
    id,
    flags,
    channel << 4,
    0,
    kind,
    modifier,
    10,
    1,
    0,
    (0xc0 + name.length()).to_byte(),
  ]
  data.append(name.to_array())
  @ipmi.decode_sdr_record(Bytes::from_array(data))
}

///|
test "FRU inventory selects only local logical inventory locators" {
  for
    record in [
      asset_test_locator(10, b"Physical", flags=0),
      asset_test_locator(10, b"Other MC", address=0x22),
      asset_test_locator(10, b"Channel", channel=1),
      asset_test_locator(10, b"LUN", flags=0x88),
      asset_test_locator(10, b"Private bus", flags=0x81),
      asset_test_locator(10, b"Memory SPD", modifier=1),
      asset_test_locator(10, b"Other type", kind=6, modifier=2),
      @ipmi.decode_sdr_record(
        b"\x01\x00\x51\x08\x0b\x07\x01\x00\x0a\x01\x00\x00\x00\x00\x00\x00",
      ),
    ] {
    assert_eq(local_inventory_id(record), None)
  }
  for kind in [b'\x08', b'\x0a', b'\x0f', b'\x10'] {
    let record = asset_test_locator(11, b"Drive Carrier", kind~, modifier=2)
    assert_eq(local_inventory_id(record), Some(b'\x0b'))
  }
}

///|
async test "FRU print retains locator names and continues after an absent local device" {
  let psu = @ipmi.decode_fru_inventory(
    b"\x01\x00\x00\x00\x01\x00\x00\xfe\x01\x06\x00\xc5LabCo\xccPower Supply\xc0\xc0\xc6SN-010\xc8AT-POWER\xc0\xc1\x00\x00\x00\x00\x00\xb0",
  )
  let psu_fields = " Product Manufacturer  : LabCo\n Product Name          : Power Supply\n" +
    " Product Serial        : SN-010\n Product Asset Tag     : AT-POWER\n\n"
  let absent = asset_test_locator(12, b"Spare Supply")
  let slot_a = asset_test_locator(10, b"PSU Slot A")
  let builtin_alias = asset_test_locator(0, b"Board")
  let builtin_header = "FRU Device Description : Builtin FRU Device (ID 0)\n"
  let missing = "FRU Device Description : Spare Supply (ID 12)\n" +
    " Device not present (Requested sensor, data, or record not found)\n\n"
  for
    (builtin, records, expected, status, order) in [
      (false, [], builtin_header, 0, [-1]),
      (true, [builtin_alias], builtin_header + psu_fields, 0, [0, -1]),
      (
        false,
        [slot_a, absent],
        builtin_header +
        "FRU Device Description : PSU Slot A (ID 10)\n" +
        psu_fields +
        missing,
        1,
        [-1, 10, 12],
      ),
      (false, [absent, builtin_alias], builtin_header + missing, 0, [-1, 12]),
      (
        false,
        [asset_test_locator(10, b"PSU Inventory"), absent, slot_a],
        builtin_header +
        "FRU Device Description : PSU Inventory (ID 10)\n" +
        psu_fields +
        missing +
        "FRU Device Description : PSU Slot A (ID 10)\n" +
        psu_fields,
        0,
        [-1, 10, 12, 10],
      ),
    ] {
    // -1 marks the read of the SDR repository.
    let calls = []
    let (text, exit) = fru_asset_inventory(
      builtin~,
      async fn() {
        @async.pause()
        calls.push(-1)
        records
      },
      async fn(id) {
        @async.pause()
        calls.push(id.to_int())
        if id == 12 {
          Err(0xcb)
        } else {
          Ok(psu)
        }
      },
    )
    assert_eq(@utf8.decode(text), expected)
    assert_eq(exit, status)
    assert_eq(calls, order)
  }
}
