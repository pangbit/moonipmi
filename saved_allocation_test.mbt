///|
test "saved SEL allocation preserves the reported units and zero free space" {
  let info = @moonipmi.decode_saved_sel_allocation_info(
    b"\x2c\x41\x00\x00\x00\x10\x00\x00\x00\x00\x00\x01",
  )
  assert_eq((info.alloc_units, info.alloc_unit_size), (0, 16))
  assert_eq((info.free_units, info.largest_free_block, info.max_record_size), (0, 0, 1))
}

///|
test "saved central SDR allocation keeps the unit size optional" {
  let info = @moonipmi.decode_saved_sdr_allocation_info(
    b"\x2c\x21\x00\x01\x02\x00\x00\x04\x01\x01\x01\x10",
  )
  assert_eq((info.possible_units, info.unit_bytes), (Some(513), None))
  assert_eq((info.free_units, info.largest_free_units, info.max_record_units), (260, 257, 16))
}
