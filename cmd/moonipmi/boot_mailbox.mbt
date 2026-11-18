///|
fn boot_mailbox_text(
  parameter : @ipmi.BootParameter,
  names : Map[UInt32, Bytes],
) -> Bytes raise {
  let block = parameter.boot_mailbox_block()
  let prefix = @utf8.encode(
    "\{boot_parameter_header(parameter)} Selector       : \{block.block}\n",
  )
  let manufacturer = match block.manufacturer_id {
    Some(id) =>
      @utf8.encode(" IANA PEN       : \{id} [") + iana_name(names, id) + b"]\n"
    None => b""
  }
  let data = [ for byte in block.data => byte.to_hex() ].join("")
  prefix + manufacturer + @utf8.encode(" Block Data     : \{data}\n")
}
