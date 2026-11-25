///|
async fn read_local_capture(
  path : String,
  limit : Int64,
  label : String,
) -> Bytes {
  @async.with_timeout(5000, async fn() {
    guard @fs.kind(path, follow_symlink=false) is Regular else {
      raise CliError("\{label} must be a regular file, not a link")
    }
    let file = @fs.open(path, mode=ReadOnly, create_mode=OpenExisting)
    defer file.close()
    guard file.kind() is Regular else {
      raise CliError("\{label} must be a regular file")
    }
    let size = file.size()
    guard size >= 0L && size <= limit else {
      raise CliError("\{label} exceeds the \{limit}-byte limit")
    }
    let data = if size == 0L {
      b""
    } else {
      file.read_exactly_at(size.to_int(), position=0L)
    }
    let end_probe : FixedArray[Byte] = FixedArray::make(1, 0)
    guard file.read_at(end_probe, position=size) == 0 else {
      raise CliError("\{label} size changed during read")
    }
    data
  }) catch {
    CliError(message) => raise CliError(message)
    _ => raise CliError("could not read a complete \{label}")
  }
}
