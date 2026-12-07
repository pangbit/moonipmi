///|
test "saved mailbox preserves selector order and bytes before rendering text" {
  let exchanges = saved_mailbox()
  let blocks = replay_mailbox(exchanges[:])
  let expected_text = [
    "saved replay", "first block", "0123456789ABCDEF", "third block", "end marker",
  ]
  assert_eq(blocks.length(), expected_text.length())
  for index, block in blocks {
    let (_, reply) = exchanges[index]
    let end = reply.length() - 1
    assert_eq(block.block, index)
    assert_eq(block.raw, reply[7:end].to_owned())
    if index == 0 {
      assert_eq(block.manufacturer_id, Some(343))
      assert_eq(block.data, reply[13:end].to_owned())
    } else {
      assert_eq(block.manufacturer_id, None)
      assert_eq(block.data, reply[10:end].to_owned())
    }
    assert_eq(mailbox_ascii(block.data), Some(expected_text[index]))
  }
}

///|
test "saved mailbox requires the recorded end and ordered selectors" {
  let exchanges = saved_mailbox()
  let (request, _) = exchanges[5]
  let later_error = exchanges.copy()
  later_error[5] = (request, b"\x81\x04\x7b\x20\x14\x09\xc1\x02")
  let wrong_order = exchanges.copy()
  wrong_order[1] = exchanges[2]
  for fixture in [exchanges[:5], later_error[:], wrong_order[:]] {
    try replay_mailbox(fixture) catch {
      _ => ()
    } noraise {
      _ => fail("incomplete or out-of-order mailbox accepted")
    }
  }
}

///|
test "opt-in mailbox text leaves opaque bytes to the hex view" {
  assert_eq(mailbox_ascii(b"name\x00\x00"), Some("name"))
  assert_eq(mailbox_ascii(b"name\x00\x01"), None)
  assert_eq(mailbox_ascii(b"\x80name"), None)
}
