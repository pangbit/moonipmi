///|
async fn run_fru_read_capture(path : String, raw~ : Bool) -> Unit {
  let saved = @ipmi.decode_fru_read_capture(
    read_local_capture(path, 589826L, "saved FRU capture"),
  )
  if raw {
    @io.Writer::write(@stdio.stdout, saved.inventory.raw)
    return
  }
  let access = if saved.info.word_access { "word" } else { "byte" }
  let caption = "Saved FRU inventory (reassembled, source not verified)\n" +
    "  Local ID : 0x\{saved.local_device_id.to_hex()}\n" +
    "  Size     : \{saved.info.size_bytes} bytes\n" +
    "  Access   : \{access}\n"
  let fields = fru_print_text(saved.inventory, label_binary_identity=true)
  let body = if fields.is_empty() {
    b"FRU image: no formatted chassis, board or product fields\n"
  } else {
    fields
  }
  @io.Writer::write(@stdio.stdout, @utf8.encode(caption) + body)
}
