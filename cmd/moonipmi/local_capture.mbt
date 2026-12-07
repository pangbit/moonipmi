///|
priv struct CaptureFileVersion {
  size : Int64
  modified : (Int64, Int32)
  changed : (Int64, Int32)
}

///|
async fn capture_file_version(file : @fs.File, size : Int64) -> CaptureFileVersion {
  { size, modified: file.mtime(), changed: file.ctime() }
}

///|
fn check_capture_file_version(
  before : CaptureFileVersion,
  after : CaptureFileVersion,
  label : String,
) -> Unit raise CliError {
  guard before.size == after.size else {
    raise CliError("\{label} size changed during read")
  }
  guard before.modified == after.modified && before.changed == after.changed else {
    raise CliError("\{label} metadata changed during read")
  }
}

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
    // The installed fs.open cannot request an atomic no-follow. Recheck the
    // visible path before reading, but do not treat it as a snapshot guarantee.
    guard @fs.kind(path, follow_symlink=false) is Regular else {
      raise CliError("\{label} must be a regular file, not a link")
    }
    let size = file.size()
    guard size >= 0L && size <= limit else {
      raise CliError("\{label} exceeds the \{limit}-byte limit")
    }
    let before = capture_file_version(file, size)
    let data = if size == 0L {
      b""
    } else {
      file.read_exactly_at(size.to_int(), position=0L)
    }
    let end_probe : FixedArray[Byte] = FixedArray::make(1, 0)
    guard file.read_at(end_probe, position=size) == 0 else {
      raise CliError("\{label} size changed during read")
    }
    check_capture_file_version(before, capture_file_version(file, file.size()), label)
    data
  }) catch {
    CliError(message) => raise CliError(message)
    _ => raise CliError("could not read a complete \{label}")
  }
}

///|
async fn save_new_local_capture(
  path : String,
  capture : Bytes,
  label : String,
) -> Bool {
  // Write beside the destination so the completed file can be renamed without
  // replacing an existing capture, even when two exports target the same name.
  let directory = match path.rev_find("/") {
    Some(separator) => path[:separator + 1].to_owned()
    None => ""
  }
  let suffix = @crypto.random(12).to_array().map(b => b.to_hex()).join("")
  let temporary = directory + ".moonipmi-" + suffix
  try {
    let file = @fs.create(temporary, allow_existing=false, permission=0o600)
    errdefer (@fs.remove(temporary) catch { _ => () })
    {
      defer file.close()
      @io.Writer::write(file, capture)
      file.sync(only_data=true)
    }
    @fs.rename(temporary, path, replace=false)
  } catch {
    @os_error.OSError(_) as error => {
      let reason = if error.is_EEXIST() {
        "output already exists"
      } else {
        Show::to_string(error)
      }
      @io.Writer::write(
        @stdio.stderr,
        "moonipmi: cannot save \{label} '\{path}': \{reason}\n",
      )
      return false
    }
    error => raise error
  }
  true
}

///|
// Derived option fields are omitted by default. These schemas keep explicit
// nulls so a missing value cannot be confused with an omitted schema field.
fn[T : @json.ToJson] capture_json_nullable(value : T?) -> Json {
  match value {
    Some(value) => @json.ToJson::to_json(value)
    None => Json::null()
  }
}
