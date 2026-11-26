///|
test "saved firmware JSON distinguishes absent auxiliary bytes from reported zeros" {
  let before = b"\x1c\x01\x00\x20\x81\x02\x07\x02\x00\x57\x01\x00\x34\x12"
  let zeros = before + b"\x00\x00\x00\x00"
  let result = @ipmi.compare_saved_device_firmware(before, zeros, same_device=true)
  let expected : Json = {
    "schema": "moonipmi.saved-firmware-diff/v1",
    "before": { "major": 2, "minor_bcd_hex": "07", "auxiliary": Json::null() },
    "after": { "major": 2, "minor_bcd_hex": "07", "auxiliary": [0, 0, 0, 0] },
    "revision_changed": false,
    "auxiliary_status": "not_comparable",
  }
  assert_true(saved_firmware_comparison_json(result) == expected)
}

///|
test "OEM products preserve vendor identity, duplicate order and unknown formatting" {
  assert_eq(oem_products.length(), 831)
  assert_eq(product_name(343U, 0x000c), "TSRLT2")
  assert_eq(product_name(24339U, 0x9700), "aTCA-9700")
  assert_eq(product_name(10876U, 0x060c), "X8DTU+")
  assert_eq(product_name(0xfffffeU, 0x1234), "Great Debuggable BMC")
  assert_eq(product_name(49769U, 0x0015), "TATLIN.ARCHIVE/xS BMC")
  assert_eq(product_name(0U, 0x000c), "Unknown (0x0C)")
  assert_eq(product_name(343U, 0), "Unknown (0x00)")
  assert_eq(product_name(343U, 0xffff), "Unknown (0xFFFF)")
}

///|
test "device info preserves raw name bytes, hex revisions, bit order and auxiliary bytes" {
  let wire : Array[Byte] = [0x81, 0x1c, 0x63, 0x20, 0, 1, 0]
  wire.append(
    b"\xff\xff\xff\xab\xaf\x81\x03\x02\x01\x8a\x00\x00\x80\xab\xff".to_array(),
  )
  let mut sum = 0
  for byte in wire[3:] {
    sum += byte.to_int()
  }
  wire.push((-sum & 255).to_byte())
  let device = @ipmi.decode_response(Bytes::from_array(wire), 6, 1, 0).device_id()
  assert_eq(
    device_info_text(device, iana_names(b"66051\n  Byte \xff\x80\n")),
    b"Device ID                 : 255\nDevice Revision           : 15\nFirmware Revision         : 127.ab\nIPMI Version              : f.a\nManufacturer ID           : 66051\nManufacturer Name         : Byte \xff\x80\nProduct ID                : 138 (0x008a)\nProduct Name              : Unknown (0x8A)\nDevice Available          : no\nProvides Device SDRs      : yes\nAdditional Device Support :\n    Sensor Device\n    Chassis Device\nAux Firmware Rev Info     : \n    0x00\n    0x80\n    0xab\n    0xff\n",
  )
}
