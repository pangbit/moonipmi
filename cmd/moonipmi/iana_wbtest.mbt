///|
test "IANA names preserve record indentation, first duplicates and byte strings" {
  let names = iana_names(
    b"header\n343\n  Synthetic fixture vendor\n    contact\n343\n  Later duplicate\n66051 suffix\n  Byte \xff\x80\x00ignored\n8\n   Too indented\n9\n Not enough indentation\n10\n  CR name\r\n11\n  \n",
  )
  assert_eq(iana_name(names, 343), b"Synthetic fixture vendor")
  assert_eq(iana_name(names, 0x010203), b"Byte \xff\x80")
  assert_eq(iana_name(names, 8), b"Unknown (0x08)")
  assert_eq(iana_name(names, 9), b"Unknown (0x09)")
  assert_eq(iana_name(names, 10), b"CR name\r")
  assert_eq(iana_name(names, 11), b"")
}

///|
test "IANA fixed names keep reference precedence and unknown hexadecimal width" {
  let names = iana_names(
    b"0\n  Registry zero\n1048575\n  Registry reserved\n16777214\n  Registry debug\n",
  )
  assert_eq(iana_name(names, 0), b"Unknown")
  assert_eq(iana_name(names, 0x0fffff), b"Unspecified")
  assert_eq(iana_name(names, 0xfffffe), b"Registry debug")
  assert_eq(iana_name(Map([]), 0xfffffe), b"A Debug Assisting Company, Ltd.")
  assert_eq(iana_name(names, 1), b"Unknown (0x01)")
  assert_eq(iana_name(names, 0x800001), b"Unknown (0x800001)")
  assert_eq(iana_name(names, 0xffffff), b"Unknown (0xFFFFFF)")
}

///|
test "mailbox output uses the reported selector and complete raw binary content" {
  let parameter = initiator_fixture(
    b"\x00\x57\x01\x00\x00\xff\x80\x0a",
    reported=0x87,
  )
  assert_eq(
    boot_parameter_text(
      parameter,
      7,
      names=iana_names(b"343\n  Synthetic fixture vendor\n"),
    ),
    b"Boot parameter version: 255\nBoot parameter 7 is invalid/locked\nBoot parameter data: 0057010000ff800a\n Selector       : 0\n IANA PEN       : 343 [Synthetic fixture vendor]\n Block Data     : 00ff800a\n",
  )
  assert_eq(
    boot_parameter_text(initiator_fixture(b"\xff", reported=7), 7),
    b"Boot parameter version: 255\nBoot parameter 7 is valid/unlocked\nBoot parameter data: ff\n Selector       : 255\n Block Data     : \n",
  )
}

///|
test "IANA default candidates preserve HOME and configured directory semantics" {
  assert_eq(
    iana_paths(
      Some("/fixture/user"),
      ".local/usr/share/misc",
      "/usr/local/share/misc",
    ),
    [
      "/fixture/user/.local/usr/share/misc/enterprise-numbers", "/usr/local/share/misc/enterprise-numbers",
    ],
  )
  assert_eq(iana_paths(None, "unused", "/fixture/system"), [
    "/fixture/system/enterprise-numbers",
  ])
  assert_eq(iana_paths(Some(""), "relative", "system"), [
    "/relative/enterprise-numbers", "system/enterprise-numbers",
  ])
}

///|
async test "IANA default loading uses the first opened file without merging" {
  let fixture = @fs.tmpdir(prefix="moonipmi-iana")
  defer @fs.rmdir(fixture, recursive=true)
  let user = "\{fixture}/user"
  let system = "\{fixture}/system"
  @fs.write_file(user, b"343\n  User fixture\n")
  @fs.write_file(system, b"343\n  System fixture\n66051\n  System only\n")
  let names = read_iana_paths([user, system])
  assert_eq(iana_name(names, 343), b"User fixture")
  assert_eq(iana_name(names, 66051), b"Unknown (0x10203)")
  @fs.write_file(user, b"")
  assert_eq(read_iana_paths([user, system]).length(), 0)
  @fs.write_file(user, b"not a registry entry\n")
  assert_eq(read_iana_paths([user, system]).length(), 0)
}

///|
async test "IANA default loading falls back only after open failure" {
  let fixture = @fs.tmpdir(prefix="moonipmi-iana-fallback")
  defer @fs.rmdir(fixture, recursive=true)
  let system = "\{fixture}/system"
  @fs.write_file(system, b"343\n  System fixture\n")
  assert_eq(
    iana_name(read_iana_paths(["\{fixture}/missing", system]), 343),
    b"System fixture",
  )
  assert_eq(
    iana_name(read_iana_paths(["\{system}/not-a-directory", system]), 343),
    b"System fixture",
  )
  assert_eq(read_iana_paths(["\{fixture}/missing"]).length(), 0)
}
