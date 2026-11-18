///|
fn boot_response(code : Byte, data : Bytes) -> @moonipmi.Response raise {
  let wire : Array[Byte] = [0x81, 0x04, 0x7b, 0x20, 0, 9, code]
  wire.append(data.to_array())
  let mut sum = 0
  for b in wire[3:] {
    sum += b.to_int()
  }
  wire.push((-sum & 255).to_byte())
  @moonipmi.decode_response(Bytes::from_array(wire), 0, 9, 0)
}

///|
test "boot parameter header retains unknown version, invalid bit and all raw data" {
  for (version, selector) in [(1, 5), (0, 0), (255, 255), (0xf1, 0x85)] {
    let raw = Bytes::from_array([version.to_byte(), selector.to_byte(), 0, 0xff])
    let parameter = boot_response(0, raw).boot_parameter()
    assert_eq(parameter.version, version)
    assert_eq(parameter.parameter, selector & 127)
    assert_eq(parameter.invalid, selector >= 128)
    assert_eq(parameter.data, b"\x00\xff")
    assert_eq(parameter.raw, raw)
  }
  assert_eq(boot_response(0, b"\x01\x7f").boot_parameter().data, b"")
}

///|
test "boot flag fields isolate all forty wire bits and preserve reserved bits" {
  for bit in 0..<40 {
    let data = Array::make(5, b'\x00')
    data[bit / 8] = (1 << (bit % 8)).to_byte()
    let raw = Bytes::from_array([b'\xff', b'\x85'] + data + [b'\xaa'])
    let flags = boot_response(0, raw).boot_parameter().boot_flags()
    let enabled = [
      flags.valid,
      flags.persistent,
      flags.efi,
      flags.clear_cmos,
      flags.keyboard_locked,
      flags.screen_blank,
      flags.reset_locked,
      flags.power_button_locked,
      flags.force_progress_event_traps,
      flags.bypass_user_password,
      flags.sleep_button_locked,
      flags.bios_shared_mode,
    ]
    [7, 6, 5, 15, 14, 9, 8, 23, 20, 19, 18, 27].eachi((index, wire_bit) => {
      assert_eq(enabled[index], bit == wire_bit)
    })
    assert_eq(
      flags.boot_device,
      if bit >= 10 && bit <= 13 {
        1 << (bit - 10)
      } else {
        0
      },
    )
    assert_eq(
      flags.bios_verbosity,
      if bit >= 21 && bit <= 22 {
        1 << (bit - 21)
      } else {
        0
      },
    )
    assert_eq(
      flags.console_redirection,
      if bit >= 16 && bit <= 17 {
        1 << (bit - 16)
      } else {
        0
      },
    )
    assert_eq(
      flags.bios_mux_override,
      if bit >= 24 && bit <= 26 {
        1 << (bit - 24)
      } else {
        0
      },
    )
    assert_eq(
      flags.device_instance,
      if bit >= 32 && bit <= 36 {
        1 << (bit - 32)
      } else {
        0
      },
    )
    assert_eq(flags.raw, Bytes::from_array(data + [b'\xaa']))
  }
}

///|
test "boot parameter decoders reject completions, missing fields and wrong layouts" {
  for
    (code, raw) in [
      (0x80, b"\x01\x05"),
      (0xd4, b"\x01\x05"),
      (0, b""),
      (0, b"\x01"),
    ] {
    try boot_response(code.to_byte(), raw).boot_parameter() catch {
      _ => ()
    } noraise {
      _ => fail("unsuccessful or incomplete boot parameter accepted")
    }
  }
  for length in 0..<5 {
    let raw = Bytes::from_array(
      [b'\x01', b'\x05'] + Array::make(length, b'\x00'),
    )
    try boot_response(0, raw).boot_parameter().boot_flags() catch {
      _ => ()
    } noraise {
      _ => fail("incomplete Boot Flags accepted")
    }
  }
  try
    boot_response(0, b"\x01\x04\x00\x00\x00\x00\x00")
    .boot_parameter()
    .boot_flags()
  catch {
    _ => ()
  } noraise {
    _ => fail("another parameter interpreted as Boot Flags")
  }
}
