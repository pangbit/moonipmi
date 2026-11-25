///|
fn fru_area_info_text(id : Byte, info : @ipmi.FruInfo) -> String {
  let mode = if info.word_access { "word" } else { "byte" }
  "FRU ID \{id.to_int()}: reported inventory area metadata\n" +
  "  Size in bytes : \{info.size_bytes}\n" +
  "  Access mode   : \{mode}\n"
}
