///|
fn lan_cipher_json(config : @ipmi.LanCipherConfiguration) -> Json {
  let output : Json = {
    "count_field": lan_parameter_field_json(config.count_field),
    "advertised_count": config.suites.advertised_count,
    "reserved": config.suites.reserved,
    "ids": config.suites.ids,
    "ids_field": lan_parameter_field_json(config.suites.field),
    "privilege_reserved": config.privileges.reserved,
    "maximum_privileges": config.privileges.maximum_privileges,
    "unused_high_nibble": config.privileges.unused_high_nibble,
    "symbols": config.privileges.symbols(),
    "privileges_field": lan_parameter_field_json(config.privileges.field),
  }
  output
}

///|
fn lan_password_policy_json(policy : @ipmi.LanBadPasswordPolicy) -> Json {
  let output : Json = {
    "threshold": policy.threshold,
    "disable_on_invalid_password": policy.disable_on_invalid_password,
    "attempt_count_reset_seconds": policy.attempt_count_reset_seconds,
    "user_lockout_seconds": policy.user_lockout_seconds,
    "field": lan_parameter_field_json(policy.field),
  }
  output
}

///|
async fn run_lan_policy_case(
  client : @ipmi.Client,
  parts : Array[StringView],
) -> Unit {
  guard parts.length() == 3 else { fail("missing LAN policy parameters") }
  let channel = @string.parse_int(parts[1])
  if parts[0] == "lan-ciphers" {
    println(
      lan_cipher_json(
        client.lan_cipher_configuration(
          channel,
          timeout_ms=@string.parse_int(parts[2]),
        ),
      ).stringify(),
    )
  } else {
    println(
      lan_password_policy_json(client.lan_bad_password_policy(channel~)).stringify(),
    )
  }
}
