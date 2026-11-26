///|
fn asset_test_locator(
  id : Byte,
  name : Bytes,
  address~ : Byte = 0x20,
  flags~ : Byte = 0x80,
  channel~ : Byte = 0,
  kind~ : Byte = 0x10,
  modifier~ : Byte = 0,
  instance~ : Byte = 1,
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
    instance,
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
      asset_test_locator(0xff, b"Reserved ID"),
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

///|
fn asset_test_supplies() -> (@ipmi.FruInventory, @ipmi.FruInventory) raise {
  let header = b"\x01\x00\x00\x00\x01\x00\x00\xfe"
  let first = @ipmi.decode_fru_inventory(
    header +
    b"\x01\x05\x00\xc5LabCo\xc8Supply A\xc0\xc0\xc7SN-A010\xc7AT-A010\xc0\xc1\x00\xfb",
  )
  // Language code 1, packed manufacturer/name/serial, and empty type-3 fields.
  let second = @ipmi.decode_fru_inventory(
    header +
    b"\x01\x04\x01\x83\x6c\x28\xce\x86\x73\x0d\xc3\x6c\x0e\x88\xc0\xc0\x86\xb3\xdb\x88\x10\x14\x45\xc0\xc0\xc1\x00\x00\x00\x00\x00\x84",
  )
  (first, second)
}

///|
async test "FRU print labels binary identity for built-in and located assets" {
  let header = b"\x01\x00\x00\x00\x01\x00\x00\xfe"
  let builtin = @ipmi.decode_fru_inventory(
    header + b"\x01\x03\x00\xc0\xc0\xc0\xc0\x02\x01\x02\xc40102\xc0\xc1\x00\x00\x00\x00\x00\x00\xef",
  )
  let located = @ipmi.decode_fru_inventory(
    header + b"\x01\x03\x00\xc0\xc0\xc0\xc0\xc40102\x02\x01\x02\xc0\xc1\x00\x00\x00\x00\x00\x00\xef",
  )
  let slot = asset_test_locator(10, b"PSU Slot A")
  let (output, status) = fru_asset_inventory(builtin=true, () => [slot], id => {
    match id {
      0 => Ok(builtin)
      10 => Ok(located)
      _ => fail("unexpected FRU ID")
    }
  })
  assert_eq(status, 0)
  assert_eq(
    @utf8.decode(output),
    "FRU Device Description : Builtin FRU Device (ID 0)\n" +
    " Product Serial (raw hex): 0102\n Product Asset Tag     : 0102\n\n" +
    "FRU Device Description : PSU Slot A (ID 10)\n" +
    " Product Serial        : 0102\n Product Asset Tag (raw hex): 0102\n\n",
  )
}

///|
async test "FRU print keeps both assets with a Latin-1 locator heading" {
  let (first, second) = asset_test_supplies()
  let records = [
    asset_test_locator(10, b"Power Bay A"),
    asset_test_locator(11, b"Pi\xe8ce ", instance=2),
  ]
  let ids = []
  let (output, status) = fru_asset_inventory(builtin=false, () => records, id => {
    ids.push(id.to_int())
    match id {
      10 => Ok(first)
      11 => Ok(second)
      _ => fail("unexpected FRU ID")
    }
  }) catch {
    CliError(message) => {
      let visited = ids.map(id => id.to_string()).join(", ")
      fail("FRU listing failed after reading IDs [\{visited}]: \{message}")
    }
    other => raise other
  }
  assert_eq(status, 0)
  assert_eq(ids, [10, 11])
  assert_eq(
    @utf8.decode(output),
    "FRU Device Description : Builtin FRU Device (ID 0)\n" +
    "FRU Device Description : Power Bay A (ID 10)\n" +
    " Product Manufacturer  : LabCo\n Product Name          : Supply A\n" +
    " Product Serial        : SN-A010\n Product Asset Tag     : AT-A010\n\n" +
    "FRU Device Description : Pièce  (ID 11)\n" +
    " Product Manufacturer  : LABS\n Product Name          : SUPPLY B\n" +
    " Product Serial        : SN-B0011\n\n",
  )
}

///|
async test "FRU inventory keeps both local assets when a language-dependent field is empty" {
  let (first, second) = asset_test_supplies()
  let records = [
    asset_test_locator(10, b"Power Bay A"),
    asset_test_locator(11, b"Power Bay B", instance=2),
    asset_test_locator(10, b"Bay A Alias"),
  ]
  let ids = []
  let (output, status) = fru_asset_inventory(builtin=false, () => records, id => {
    ids.push(id.to_int())
    match id {
      10 => Ok(first)
      11 => Ok(second)
      _ => fail("unexpected FRU ID")
    }
  })
  let first_fields = " Product Manufacturer  : LabCo\n Product Name          : Supply A\n" +
    " Product Serial        : SN-A010\n Product Asset Tag     : AT-A010\n\n"
  let second_fields = " Product Manufacturer  : LABS\n Product Name          : SUPPLY B\n" +
    " Product Serial        : SN-B0011\n\n"
  assert_eq(status, 0)
  assert_eq(ids, [10, 11, 10])
  assert_eq(
    @utf8.decode(output),
    "FRU Device Description : Builtin FRU Device (ID 0)\n" +
    "FRU Device Description : Power Bay A (ID 10)\n" +
    first_fields +
    "FRU Device Description : Power Bay B (ID 11)\n" +
    second_fields +
    "FRU Device Description : Bay A Alias (ID 10)\n" +
    first_fields,
  )
}

///|
test "saved FRU inventory distinguishes raw identity bytes from readable hex digits" {
  let header = b"\x01\x00\x00\x00\x01\x00\x00\xfe"
  let binary_tag = @ipmi.decode_fru_inventory(
    header + b"\x01\x03\x00\xc0\xc0\xc0\xc0\xc6SN-020\x02\x01\x02\xc0\xc1\x00\x00\x00\x00\x50",
  )
  let binary_serial = @ipmi.decode_fru_inventory(
    header + b"\x01\x03\x00\xc0\xc0\xc0\xc0\x02\x01\x02\xc40102\xc0\xc1\x00\x00\x00\x00\x00\x00\xef",
  )
  assert_eq(
    @utf8.decode(fru_print_text(binary_tag, label_binary_identity=true)),
    " Product Serial        : SN-020\n Product Asset Tag (raw hex): 0102\n",
  )
  assert_eq(
    @utf8.decode(fru_print_text(binary_serial, label_binary_identity=true)),
    " Product Serial (raw hex): 0102\n Product Asset Tag     : 0102\n",
  )
  assert_eq(
    @utf8.decode(fru_print_text(binary_tag)),
    " Product Serial        : SN-020\n Product Asset Tag     : 0102\n",
  )
}

///|
test "FRU inventory renders supported localized text and rejects a malformed field" {
  let localized = @ipmi.decode_fru_inventory(
    b"\x01\x00\x00\x00\x01\x00\x00\xfe\x01\x02\x01\xc4A\x00B\x00\xc0\xc0\xc0\xc0\xc0\xc0\xc1\x74",
  )
  assert_eq(@utf8.decode(fru_print_text(localized)), " Product Manufacturer  : AB\n")
  let malformed = @ipmi.decode_fru_inventory(
    b"\x01\x00\x00\x00\x01\x00\x00\xfe\x01\x02\x01\xc4\x3d\xd8B\x00\xc0\xc0\xc0\xc0\xc0\xc0\xc1\xa0",
  )
  let error = try {
    ignore(fru_print_text(malformed))
    None
  } catch {
    CliError(message) => Some(message)
    other => raise other
  }
  assert_eq(error, Some("unsupported FRU field encoding"))
}
