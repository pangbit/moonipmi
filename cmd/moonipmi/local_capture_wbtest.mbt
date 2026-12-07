///|
test "local capture compare detects both size and same-size metadata changes" {
  let initial : CaptureFileVersion = {
    size: 32L,
    modified: (20L, 1),
    changed: (21L, 1),
  }
  check_capture_file_version(initial, initial, "capture")
  for
    (actual, error) in [
      ({ ..initial, size: 31L, }, "capture size changed during read"),
      ({ ..initial, size: 33L, }, "capture size changed during read"),
      (
        { ..initial, modified: (20L, 2), },
        "capture metadata changed during read",
      ),
      (
        { ..initial, changed: (21L, 2), },
        "capture metadata changed during read",
      ),
    ] {
    try check_capture_file_version(initial, actual, "capture") catch {
      CliError(message) => assert_eq(message, error)
    } noraise {
      _ => fail("changed capture version was not detected")
    }
  }
}

///|
test "physical FRU address details are scoped to saved SEL text" {
  let record = @ipmi.decode_sel_record(
    b"\x21\x00\x02\x00\x00\x00\x20\x20\x00\x04\x28\x31\x6f\xf5\x00\xa4",
  )
  let regular = @utf8.decode(sel_get_text(record, false))
  let saved = @utf8.decode(sel_capture_record_text(record, false))
  assert_false(regular.contains("Reported FRU Address"))
  assert_true(saved.contains("Reported FRU Address: 0x52 (7-bit, LUN 0, private bus field 0)"))
}
