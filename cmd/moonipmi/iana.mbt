///|
// IANA PEN records: decimal at column zero, organisation on the following line
// after exactly two spaces. Keep name bytes, first duplicate and C-string NUL.
fn iana_names(registry : Bytes) -> Map[UInt32, Bytes] {
  let lines : Array[BytesView] = []
  let mut start = 0
  for index in 0..<=registry.length() {
    if index == registry.length() || registry[index] == b'\n' {
      lines.push(registry[start:index])
      start = index + 1
    }
  }
  let names : Map[UInt32, Bytes] = Map([])
  let mut index = 0
  while index < lines.length() {
    let line = lines[index]
    index += 1
    if line.is_empty() || line[0] < b'0' || line[0] > b'9' {
      continue
    }
    let mut pen = 0L
    for byte in line {
      if byte < b'0' || byte > b'9' {
        break
      }
      pen = pen * 10 + (byte.to_int() - 48).to_int64()
      if pen > 4294967295L {
        break
      }
    }
    if index == lines.length() {
      break
    }
    let name = lines[index]
    index += 1
    if pen > 4294967295L ||
      name.length() < 2 ||
      name[0] != b' ' ||
      name[1] != b' ' ||
      (name.length() > 2 && name[2] == b' ') {
      continue
    }
    let mut end = 2
    while end < name.length() && name[end] != 0 {
      end += 1
    }
    let id = pen.to_int().reinterpret_as_uint()
    if !names.contains(id) {
      names[id] = Bytes::from_array(name[2:end].to_array())
    }
  }
  names
}

///|
fn iana_name(names : Map[UInt32, Bytes], id : Int32) -> Bytes {
  match id {
    0 => b"Unknown"
    0x0fffff => b"Unspecified"
    _ =>
      match names.get(id.reinterpret_as_uint()) {
        Some(name) => name
        None if id == 0xfffffe => b"A Debug Assisting Company, Ltd."
        None => {
          let hex = id.to_string(radix=16).to_upper()
          @utf8.encode(
            "Unknown (0x\{if hex.length() < 2 { "0" + hex } else { hex }})",
          )
        }
      }
  }
}

///|
extern "C" fn iana_directory(user : Bool) -> Bytes = "moonipmi_iana_directory"

///|
fn iana_paths(
  user_root : String?,
  user_directory : String,
  system_directory : String,
) -> Array[String] {
  let paths = []
  if user_root is Some(root) {
    paths.push("\{root}/\{user_directory}/enterprise-numbers")
  }
  paths.push("\{system_directory}/enterprise-numbers")
  paths
}

///|
// Only failure to open the user file selects the system file. An opened empty
// or malformed file is authoritative; do not merge tables or retry on contents.
async fn read_iana_paths(paths : Array[String]) -> Map[UInt32, Bytes] {
  for path in paths {
    let file = @fs.open(path, mode=ReadOnly) catch {
      @os_error.OSError(_) => continue
      error => raise error
    }
    defer file.close()
    return iana_names(@io.Reader::read_all(file).binary())
  }
  // Keep the existing fixed/unknown fallback. Upstream missing-file diagnostics
  // and empty-registry behavior remain separate compatibility differences.
  Map([])
}

///|
async fn load_iana_names() -> Map[UInt32, Bytes] {
  match @env.get_env_var("IPMI_IANA_FILE") {
    Some(path) => iana_names(@fs.read_file(path).binary())
    None =>
      read_iana_paths(
        iana_paths(
          @env.get_env_var("HOME"),
          @utf8.decode(iana_directory(true)),
          @utf8.decode(iana_directory(false)),
        ),
      )
  }
}
