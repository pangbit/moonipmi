///|
test "saved Device ID firmware comparison preserves reported revisions" {
  let before = b"\x1c\x01\x00\x20\x81\x02\x07\x02\x00\x57\x01\x00\x34\x12"
  let after = b"\x1c\x01\x00\x20\x81\x02\x10\x02\x00\x57\x01\x00\x34\x12\x00\x01\x23\x45"
  let result = @moonipmi.compare_saved_device_firmware(before, after, same_device=true)
  assert_eq(result.before.major, 2)
  assert_eq(result.before.minor_bcd, b'\x07')
  assert_eq(result.before.auxiliary, None)
  assert_eq(result.after.major, 2)
  assert_eq(result.after.minor_bcd, b'\x10')
  assert_eq(result.after.auxiliary, Some(b"\x00\x01\x23\x45"))
  assert_true(result.revision_differs())
  assert_true(result.auxiliary_report_differs())
  let zeros = before + b"\x00\x00\x00\x00"
  let auxiliary = @moonipmi.compare_saved_device_firmware(zeros, before, same_device=true)
  assert_false(auxiliary.revision_differs())
  assert_true(auxiliary.auxiliary_report_differs())
  assert_eq(auxiliary.before.auxiliary, Some(b"\x00\x00\x00\x00"))
  assert_eq(auxiliary.after.auxiliary, None)
}

///|
test "saved Device ID comparison isolates firmware and requires a declaration" {
  let before = b"\x1c\x01\x00\x20\x81\x02\x07\x02\x00\x57\x01\x00\x34\x12"
  let other_fields = b"\x1c\x01\x00\x21\x01\x82\x07\x02\x01\x58\x01\x00\x35\x12"
  let fields = @moonipmi.compare_saved_device_firmware(before, other_fields, same_device=true)
  assert_false(fields.revision_differs())
  assert_false(fields.auxiliary_report_differs())
  let result = Ok(@moonipmi.compare_saved_device_firmware(before, before, same_device=false)) catch {
    e => Err(e)
  }
  guard result is Err(_) else { fail("compared firmware without a same-device declaration") }
}
