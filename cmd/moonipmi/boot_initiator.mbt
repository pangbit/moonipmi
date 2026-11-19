///|
#borrow(out)
extern "C" fn boot_timestamp_ffi(
  stamp : UInt32,
  out : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonipmi_boot_timestamp_numeric"

///|
// Keep libc's locale/timezone bytes; the reference does not require UTF-8.
fn boot_timestamp(
  stamp : UInt32,
  context~ : String = "boot initiator",
) -> Bytes raise {
  if stamp == 0xffffffffU {
    return b"Unspecified"
  }
  let out : FixedArray[Byte] = FixedArray::make(80, 0)
  let length = boot_timestamp_ffi(stamp, out, out.length())
  guard length > 0 else {
    raise CliError("\{context} timestamp could not be formatted")
  }
  Bytes::from_array(out[:length])
}

///|
fn boot_initiator_text(parameter : @ipmi.BootParameter) -> Bytes raise {
  guard parameter.parameter == 6 else {
    raise CliError("Boot Initiator Info requires parameter 6")
  }
  let data = parameter.data
  guard data.length() >= 9 else {
    raise CliError("Boot Initiator Info must contain at least 9 bytes")
  }
  let channel = data[0].to_int() & 15
  let session = [
      for index in [4, 3, 2, 1] => data[index].to_hex()
    ]
    .join("")
    .to_upper()
  let stamp = data[5].to_uint() |
    (data[6].to_uint() << 8) |
    (data[7].to_uint() << 16) |
    (data[8].to_uint() << 24)
  let timestamp = boot_timestamp(stamp)
  let header = boot_parameter_header(parameter)
  @utf8.encode(
    "\{header} Boot Initiator Info :\n    Channel Number : \{channel}\n    Session Id     : \{session}h\n    Timestamp      : ",
  ) +
  timestamp +
  b"\n"
}
