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
