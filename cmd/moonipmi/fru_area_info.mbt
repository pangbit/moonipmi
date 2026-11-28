///|
fn fru_area_info_text(id : Byte, info : @ipmi.FruInfo) -> String {
  "FRU ID \{id.to_int()}: reported inventory area metadata\n" + fru_area_info_fields(info)
}

///|
async fn read_saved_fru_area_info(path : String) -> @ipmi.FruInfo {
  let reply = read_local_capture(path, 6L, "saved Get FRU Inventory Area Info reply")
  @ipmi.decode_saved_fru_area_info(reply)
}

///|
async fn run_saved_fru_area_info(path : String) -> Unit {
  let info = read_saved_fru_area_info(path)
  @io.Writer::write(@stdio.stdout, "Saved Get FRU Inventory Area Info\n" + fru_area_info_fields(info))
}

///|
async fn saved_fru_image_length(path : String) -> Int64 {
  @async.with_timeout(5000, async fn() {
    guard @fs.kind(path, follow_symlink=false) is Regular else {
      raise CliError("saved FRU image must be a regular file, not a link")
    }
    let file = @fs.open(path, mode=ReadOnly, create_mode=OpenExisting)
    defer file.close()
    guard file.kind() is Regular && @fs.kind(path, follow_symlink=false) is Regular else {
      raise CliError("saved FRU image must be a regular file, not a link")
    }
    file.size()
  }) catch {
    CliError(message) => raise CliError(message)
    _ => raise CliError("could not measure saved FRU image length")
  }
}

///|
async fn run_fru_image_length_comparison(reply : String, image : String) -> Unit {
  let info = read_saved_fru_area_info(reply)
  let image_bytes = saved_fru_image_length(image)
  let result = info.compare_image_length(image_bytes, same_record_and_capture=true)
  let relation = match result {
    Equal => "equal"
    Shorter => "shorter"
    Longer => "longer"
  }
  @io.Writer::write(@stdio.stdout, [
    "Saved FRU lengths (same record and capture declared by caller)",
    "Reported area size (bytes): \{info.size_bytes}",
    "Saved image length (bytes): \{image_bytes}",
    "Image length relative to reported size: \{relation}",
  ].join("\n") + "\n")
}

///|
fn fru_area_info_fields(info : @ipmi.FruInfo) -> String {
  let mode = if info.word_access { "word" } else { "byte" }
  "  Size in bytes : \{info.size_bytes}\n" +
  "  Access mode   : \{mode}\n"
}
