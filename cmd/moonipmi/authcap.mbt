///|
fn authcap_privilege(text : StringView) -> Int32 raise {
  let privilege = number(text, 1, 15)
  guard privilege <= 5 || privilege == 15 else {
    raise CliError("capability query privilege must be in 1..5 or 15")
  }
  privilege
}

///|
fn authcap_yes_no(value : Bool) -> String {
  if value {
    "yes"
  } else {
    "no"
  }
}

///|
fn authcap_enabled(value : Bool) -> String {
  if value {
    "enabled"
  } else {
    "disabled"
  }
}

///|
fn authcap_text(capabilities : @ipmi.ChannelAuthCapabilities) -> String {
  let c = capabilities
  let output = StringBuilder()
  let names = []
  for
    (bit, name) in [
      (1, "NONE"),
      (2, "MD2"),
      (4, "MD5"),
      (16, "PASSWORD"),
      (32, "OEM"),
    ] {
    if (c.auth_types & bit) != 0 {
      names.push(name)
    }
  }
  output.write_string("Channel number             : \{c.channel}\n")
  output.write_string(
    "IPMI v1.5  auth types      : " +
    names.map(name => name + " ").join("") +
    "\n",
  )
  if c.v20_data_available {
    output.write_string(
      "KG status                  : " +
      (if c.kg_nonzero { "non-zero" } else { "default (all zeroes)" }) +
      "\n",
    )
  }
  output.write_string(
    "Per message authentication : \{authcap_enabled(c.per_message_auth_enabled)}\n",
  )
  output.write_string(
    "User level authentication  : \{authcap_enabled(c.user_level_auth_enabled)}\n",
  )
  output.write_string(
    "Non-null user names exist  : \{authcap_yes_no(c.non_null_usernames)}\n",
  )
  output.write_string(
    "Null user names exist      : \{authcap_yes_no(c.null_usernames)}\n",
  )
  output.write_string(
    "Anonymous login enabled    : \{authcap_yes_no(c.anonymous_login)}\n",
  )
  if c.v20_data_available {
    output.write_string(
      "Channel supports IPMI v1.5 : \{authcap_yes_no(c.ipmi15_supported)}\n",
    )
    output.write_string(
      "Channel supports IPMI v2.0 : \{authcap_yes_no(c.ipmi20_supported)}\n",
    )
  }
  if (c.auth_types & 32) != 0 {
    output.write_string("IANA Number for OEM        : \{c.oem_id}\n")
    output.write_string(
      "OEM Auxiliary Data         : 0x\{c.oem_auxiliary.to_string(radix=16)}\n",
    )
  }
  output.to_string()
}

///|
async fn run_authcap(
  client : @ipmi.Client,
  channel : Int32,
  privilege : Int32,
) -> Unit {
  let first = client.channel_auth_capabilities_response(
    privilege,
    channel~,
    version2=true,
  )
  if first.completion_code == 0 {
    @io.Writer::write(@stdio.stdout, authcap_text(first.channel_auth_capabilities()))
    return
  }
  let first_code = first.completion_code
  let second = client.channel_auth_capabilities_response(
    privilege,
    channel~,
    version2=false,
  )
  if second.completion_code != 0 {
    raise CliError(
      "Get Channel Authentication Capabilities failed (completion code \{first_code})",
    )
  }
  @io.Writer::write(@stdio.stdout, authcap_text(second.channel_auth_capabilities()))
}
