///|
test "boot mailbox block zero retains the full header, IANA and binary content" {
  for manufacturer in [0, 343, 0x800001, 0xffffff] {
    let raw = Bytes::from_array([
        b'\xfe',
        b'\x87',
        b'\x00',
        manufacturer.to_byte(),
        (manufacturer >> 8).to_byte(),
        (manufacturer >> 16).to_byte(),
      ]) +
      b"\x00\xff\x80hello\x00\xaa"
    let block = boot_response(0, raw).boot_parameter().boot_mailbox_block()
    assert_eq(block.version, 254)
    assert_eq(block.invalid, true)
    assert_eq(block.block, 0)
    assert_eq(block.manufacturer_id, Some(manufacturer))
    assert_eq(block.data, b"\x00\xff\x80hello\x00\xaa")
    assert_eq(block.raw, raw)
  }
}

///|
test "boot mailbox nonzero selectors preserve empty, normal and extra content" {
  for selector in [1, 127, 128, 254, 255] {
    for data in [b"", b"\x00\x80\xff", Bytes::make(20, 0xa5)] {
      let raw = Bytes::from_array([b'\x00', b'\x07', selector.to_byte()]) + data
      let block = boot_response(0, raw).boot_parameter().boot_mailbox_block()
      assert_eq(block.version, 0)
      assert_eq(block.invalid, false)
      assert_eq(block.block, selector)
      assert_eq(block.manufacturer_id, None)
      assert_eq(block.data, data)
      assert_eq(block.raw, raw)
    }
  }
  let block = boot_response(0, b"\x01\x07\x00\x57\x01\x00")
    .boot_parameter()
    .boot_mailbox_block()
  assert_eq(block.data, b"")
}

///|
test "boot mailbox rejects missing selectors, IANA bytes and another layout" {
  for
    raw in [
      b"\x01\x07", b"\x01\x07\x00", b"\x01\x07\x00\x57", b"\x01\x07\x00\x57\x01",
      b"\x01\x06\x01\xff",
    ] {
    try boot_response(0, raw).boot_parameter().boot_mailbox_block() catch {
      _ => ()
    } noraise {
      _ => fail("incomplete or unrelated mailbox layout accepted")
    }
  }
}
