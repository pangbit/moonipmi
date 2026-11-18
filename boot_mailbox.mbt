///|
/// One explicitly selected Boot Initiator Mailbox block. `block` is the returned
/// selector. Block zero has a little-endian IANA manufacturer number; other
/// blocks have none. `data` is binary mailbox content, without the selector or
/// IANA bytes. `raw` retains the complete boot-parameter header and data.
#derive(Eq, @debug.Debug)
pub struct BootMailboxBlock {
  version : Int32
  invalid : Bool
  block : Int32
  manufacturer_id : Int32?
  data : Bytes
  raw : Bytes
}

///|
pub extend BootMailboxBlock with Eq::{equal, not_equal}

///|
pub extend BootMailboxBlock with @debug.Debug::{to_repr}

///|
/// Decode parameter 7 without interpreting mailbox bytes as text or resolving
/// manufacturer names. Preserve all returned content, including extra bytes.
///
/// ```mbt check
/// test {
///   let response = @moonipmi.decode_response(
///     b"\x81\x04\x7b\x20\x00\x09\x00\x01\x07\x00\x57\x01\x00\x41\x36", 0, 9, 0,
///   )
///   let block = response.boot_parameter().boot_mailbox_block()
///   assert_eq(block.block, 0)
///   assert_eq(block.manufacturer_id, Some(343))
///   assert_eq(block.data, b"A")
/// }
/// ```
pub fn BootParameter::boot_mailbox_block(
  self : BootParameter,
) -> BootMailboxBlock raise ProtocolError {
  guard self.parameter == 7 else {
    raise invalid("Boot Initiator Mailbox requires parameter 7")
  }
  let data = self.data
  guard data.length() >= 1 else {
    raise invalid("Boot Initiator Mailbox must contain a block selector")
  }
  let block = data[0].to_int()
  let manufacturer_id = if block == 0 {
    guard data.length() >= 4 else {
      raise invalid(
        "Boot Initiator Mailbox block zero must contain an IANA number",
      )
    }
    Some(data[1].to_int() | (data[2].to_int() << 8) | (data[3].to_int() << 16))
  } else {
    None
  }
  {
    version: self.version,
    invalid: self.invalid,
    block,
    manufacturer_id,
    data: slice(data, if block == 0 { 4 } else { 1 }, data.length()),
    raw: self.raw,
  }
}

///|
/// Read exactly one mailbox block using ipmitool 1.8.19's `[7, block, 0]`
/// request. No enumeration, text output, acknowledgement or write is performed.
/// The specification requires Operator; the existing User privilege is unchanged.
pub async fn Client::boot_mailbox_block(
  self : Client,
  block : Byte,
) -> BootMailboxBlock {
  self.boot_parameter(7, set_selector=block).boot_mailbox_block()
}
