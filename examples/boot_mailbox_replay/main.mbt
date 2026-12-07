///|
// Synthetic IPMI messages with checksums and sequence numbers, saved in order.
fn saved_mailbox() -> Array[(Bytes, Bytes)] {
  [
    (
      b"\x20\x00\xe0\x81\x00\x09\x07\x00\x00\x6f", b"\x81\x04\x7b\x20\x00\x09\x00\x01\x07\x00\x57\x01\x00saved replay\x00\xb7",
    ),
    (
      b"\x20\x00\xe0\x81\x04\x09\x07\x01\x00\x6a", b"\x81\x04\x7b\x20\x04\x09\x00\x01\x07\x01first block\x00\x00\x00\x00\x00\x77",
    ),
    (
      b"\x20\x00\xe0\x81\x08\x09\x07\x02\x00\x65", b"\x81\x04\x7b\x20\x08\x09\x00\x01\x07\x020123456789ABCDEF\x23",
    ),
    (
      b"\x20\x00\xe0\x81\x0c\x09\x07\x03\x00\x60", b"\x81\x04\x7b\x20\x0c\x09\x00\x01\x07\x03third block\x00\x00\x00\x00\x00\x7a",
    ),
    (
      b"\x20\x00\xe0\x81\x10\x09\x07\x04\x00\x5b", b"\x81\x04\x7b\x20\x10\x09\x00\x01\x07\x04end marker\x00\x00\x00\x00\x00\x00\xe2",
    ),
    (
      b"\x20\x00\xe0\x81\x14\x09\x07\x05\x00\x56", b"\x81\x04\x7b\x20\x14\x09\xc9\xfa",
    ),
  ]
}

///|
// This replay expects a saved out-of-range reply immediately after the data.
fn replay_mailbox(
  exchanges : ArrayView[(Bytes, Bytes)],
) -> Array[@ipmi.BootMailboxBlock] raise {
  let end = exchanges.length() - 1
  guard end >= 5 && end <= 255 else {
    fail("expected at least five saved blocks and an end reply")
  }
  let blocks = []
  for index, exchange in exchanges {
    let (request, reply) = exchange
    let sequence = index & 63
    let selectors = Bytes::from_array([7, index.to_byte(), 0])
    let expected = @ipmi.encode_request(0, 9, sequence, selectors)
    guard request == expected else {
      fail("unexpected saved request for block \{index}")
    }
    let response = @ipmi.decode_response(reply, 0, 9, sequence)
    if index == end {
      guard response.completion_code == 0xc9 && response.data.length() == 0 else {
        fail("expected saved C9 end reply for block \{index}")
      }
      break
    }
    guard response.completion_code == 0 && response.data.length() == 19 else {
      fail("expected a successful 16-byte mailbox block at selector \{index}")
    }
    let block = response.boot_parameter().boot_mailbox_block()
    guard block.block == index && block.version == 1 && !block.invalid else {
      fail(
        "saved mailbox header does not match selector \{index} and layout version 1",
      )
    }
    blocks.push(block)
  }
  blocks
}

///|
// Use only for content known to be printable ASCII with optional zero padding.
fn mailbox_ascii(data : Bytes) -> String? {
  let text = []
  let mut padding = false
  for byte in data {
    if byte == 0 {
      padding = true
    } else {
      guard !padding && byte >= 0x20 && byte <= 0x7e else { return None }
      text.push(byte.to_int().unsafe_to_char())
    }
  }
  Some(String::from_array(text))
}

///|
fn main raise {
  let args = @env.args()
  let show_text = match args[1:] {
    [] => false
    ["--text"] => true
    _ => fail("usage: boot_mailbox_replay [--text]")
  }
  let blocks = replay_mailbox(saved_mailbox()[:])
  for block in blocks {
    if block.manufacturer_id is Some(number) {
      println("IANA PEN: \{number}")
    }
    let hex = [ for byte in block.data => byte.to_hex() ].join("")
    println("Block \{block.block} hex: \{hex}")
    if show_text && mailbox_ascii(block.data) is Some(text) {
      println("Block \{block.block} text: \{text}")
    }
  }
  println("Saved C9 end reply at selector \{blocks.length()}")
}
