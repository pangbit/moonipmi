///|
fn fru_area_info_text(id : Byte, info : @ipmi.FruInfo) -> String {
  "FRU ID \{id.to_int()}: reported inventory area metadata\n" + fru_area_info_fields(info)
}

///|
async fn run_saved_fru_area_info(path : String) -> Unit {
  let reply = read_local_capture(path, 6L, "saved Get FRU Inventory Area Info reply")
  let info = @ipmi.decode_saved_fru_area_info(reply)
  @stdio.stdout.write("Saved Get FRU Inventory Area Info\n" + fru_area_info_fields(info))
}

///|
fn fru_area_info_fields(info : @ipmi.FruInfo) -> String {
  let mode = if info.word_access { "word" } else { "byte" }
  "  Size in bytes : \{info.size_bytes}\n" +
  "  Access mode   : \{mode}\n"
}
