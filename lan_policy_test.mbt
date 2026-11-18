///|
fn policy_field(
  parameter : @moonipmi.LanParameter,
  data : Bytes,
) -> @moonipmi.LanParameterField raise {
  lan_response(0, b"\xfe" + data).lan_parameter(parameter)
}

///|
test "LAN cipher IDs follow count up to sixteen and keep unused bytes" {
  let data = b"\xe7\xff\x80\x00\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f"
  let field = policy_field(CipherSuites, data)
  for count in [0, 1, 15, 16, 17, 255] {
    let count_field = policy_field(
      CipherSuiteCount,
      Bytes::from_array([count.to_byte(), 0xaa]),
    )
    let result = field.cipher_suite_ids(count_field)
    assert_eq(result.advertised_count, count)
    assert_eq(result.reserved, 0xe7)
    let length = if count < 16 { count } else { 16 }
    assert_eq(result.ids, data[1:1 + length].to_array().map(b => b.to_int()))
    assert_eq(result.field, field)
    assert_eq(count_field.raw, Bytes::from_array([0xfe, count.to_byte(), 0xaa]))
  }
  let empty = policy_field(CipherSuites, b"\xa5").cipher_suite_ids(
    policy_field(CipherSuiteCount, b"\x00"),
  )
  assert_eq(empty.ids, [])
  assert_eq(empty.reserved, 0xa5)
}

///|
test "LAN cipher IDs reject missing counted bytes and wrong parameter kinds" {
  for
    (field, count) in [
      (
        policy_field(CipherSuites, b"\x00"),
        policy_field(CipherSuiteCount, b"\x01"),
      ),
      (
        policy_field(CipherSuites, Bytes::make(16, 0)),
        policy_field(CipherSuiteCount, b"\x10"),
      ),
      (
        policy_field(CipherSuites, Bytes::make(18, 0)),
        policy_field(CipherSuiteCount, b"\x00"),
      ),
      (
        policy_field(SetInProgress, b"\x00"),
        policy_field(CipherSuiteCount, b"\x00"),
      ),
      (
        policy_field(CipherSuites, b"\x00"),
        policy_field(SetInProgress, b"\x00"),
      ),
    ] {
    try field.cipher_suite_ids(count) catch {
      _ => ()
    } noraise {
      _ => fail("invalid counted cipher layout accepted")
    }
  }
}

///|
test "LAN cipher privileges retain all nibbles and reference fifteen symbols" {
  let field = policy_field(
    CipherPrivileges,
    b"\xa5\x10\x32\x54\x76\x98\xba\xdc\xfe",
  )
  let result = field.cipher_privileges()
  assert_eq(result.reserved, 0xa5)
  assert_eq(result.maximum_privileges, [ for index in 0..<15 => index ])
  assert_eq(result.unused_high_nibble, 15)
  assert_eq(result.symbols(), "XcuoaOXXXXXXXXX")
  assert_eq(result.field, field)
}

///|
test "LAN bad-password policy preserves flags and unsigned ten-second intervals" {
  let field = policy_field(BadPasswordThreshold, b"\xff\xff\xff\xff\x01\x80")
  let result = field.bad_password_policy()
  assert_eq(result.threshold, 255)
  assert_eq(result.disable_on_invalid_password, true)
  assert_eq(result.attempt_count_reset_seconds, 655350)
  assert_eq(result.user_lockout_seconds, 327690)
  assert_eq(result.field, field)
  let disabled = policy_field(BadPasswordThreshold, b"\xfe\x00\x00\x00\x00\x00").bad_password_policy()
  assert_eq(disabled.disable_on_invalid_password, false)
  assert_eq(disabled.attempt_count_reset_seconds, 0)
  assert_eq(disabled.user_lockout_seconds, 0)
}

///|
test "LAN policy typed layouts reject extra bytes without changing raw decoding" {
  let privileges = policy_field(CipherPrivileges, Bytes::make(10, 0xff))
  let policy = policy_field(BadPasswordThreshold, Bytes::make(7, 0xff))
  assert_eq(privileges.data.length(), 10)
  assert_eq(policy.data.length(), 7)
  for field in [privileges, policy] {
    try field.cipher_privileges() catch {
      _ => ()
    } noraise {
      _ => fail("bad privilege layout accepted")
    }
    try field.bad_password_policy() catch {
      _ => ()
    } noraise {
      _ => fail("bad password-policy layout accepted")
    }
  }
}
