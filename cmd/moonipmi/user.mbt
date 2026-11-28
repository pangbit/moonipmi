///|
fn user_channel(text : StringView) -> Int32 raise {
  let channel = number(text, 0, 15)
  guard channel <= 11 || channel >= 14 else {
    raise CliError("channel must be in 0..11, 14 or 15")
  }
  channel
}

///|
fn user_summary_text(access : @ipmi.UserAccess, csv : Bool) -> String {
  if csv {
    "\{access.max_user_ids},\{access.enabled_user_ids},\{access.fixed_user_ids}\n"
  } else {
    "Maximum IDs\t    : \{access.max_user_ids}\n" +
    "Enabled User Count  : \{access.enabled_user_ids}\n" +
    "Fixed Name Count    : \{access.fixed_user_ids}\n"
  }
}

///|
async fn run_user_summary(
  client : @ipmi.Client,
  channel : Int32,
  csv : Bool,
) -> Unit {
  let access = client.user_access(1, channel~)
  @io.Writer::write(@stdio.stdout, user_summary_text(access, csv))
}

///|
fn user_privilege(value : Int32) -> String {
  match value {
    1 => "CALLBACK"
    2 => "USER"
    3 => "OPERATOR"
    4 => "ADMINISTRATOR"
    5 => "OEM"
    15 => "NO ACCESS"
    _ =>
      "Unknown (0x" +
      value.to_string(radix=16).pad_start(2, '0').to_upper() +
      ")"
  }
}

///|
fn user_name_text(name : @ipmi.UserName?) -> String raise {
  guard name is Some(name) else { return "" }
  guard name.data.to_array().all(b => b.to_int() >= 0x20 && b.to_int() <= 0x7e) else {
    raise CliError("unsupported user name encoding")
  }
  String::from_array(name.data.to_array().map(b => b.to_int().unsafe_to_char()))
}

///|
fn user_list_text(
  records : Array[@ipmi.UserRecord],
  csv : Bool,
) -> String raise {
  let output = StringBuilder()
  if !csv {
    output.write_string(
      "ID  Name\t     Callin  Link Auth\tIPMI Msg   Channel Priv Limit\n",
    )
  }
  for record in records {
    let name = user_name_text(record.name)
    let access = record.access
    if csv {
      output.write_string(
        "\{record.user_id},\{name},\{access.call_in_allowed},\{access.link_authentication},\{access.ipmi_messaging},\{user_privilege(access.privilege_limit)}\n",
      )
    } else {
      output.write_string(record.user_id.to_string().pad_end(4, ' '))
      output.write_string(name.pad_end(17, ' '))
      for
        (flag, width) in [
          (access.call_in_allowed, 8),
          (access.link_authentication, 11),
          (access.ipmi_messaging, 11),
        ] {
        output.write_string(
          (if flag { "true " } else { "false" }).pad_end(width, ' '),
        )
      }
      output.write_string(user_privilege(access.privilege_limit) + "\n")
    }
  }
  output.to_string()
}

///|
async fn run_user_list(
  client : @ipmi.Client,
  channel : Int32,
  csv : Bool,
) -> Unit {
  let records = client.users(channel~, mode=@ipmi.FollowMaximum)
  @io.Writer::write(@stdio.stdout, user_list_text(records, csv))
}

///|
fn user_enable_status(value : Int32) -> String {
  match value {
    0 => "unknown"
    1 => "enabled"
    2 => "disabled"
    _ => "reserved"
  }
}

///|
fn user_detail_text(records : Array[@ipmi.UserRecord]) -> String raise {
  if records.is_empty() {
    return ""
  }
  let output = StringBuilder()
  let first = records[0].access
  output.write_string(
    "Maximum User IDs     : \{first.max_user_ids}\n" +
    "Enabled User IDs     : \{first.enabled_user_ids}\n",
  )
  for record in records {
    let access = record.access
    output.write_string("\nUser ID              : \{record.user_id}\n")
    output.write_string(
      "User Name            : \{user_name_text(record.name)}\n",
    )
    output.write_string(
      "Fixed Name           : \{if record.user_id <= access.fixed_user_ids { "Yes" } else { "No" }}\n" +
      "Access Available     : \{if access.call_in_allowed { "call-in / callback" } else { "callback" }}\n" +
      "Link Authentication  : \{if access.link_authentication { "enabled" } else { "disabled" }}\n" +
      "IPMI Messaging       : \{if access.ipmi_messaging { "enabled" } else { "disabled" }}\n" +
      "Privilege Level      : \{user_privilege(access.privilege_limit)}\n" +
      "Enable Status        : \{user_enable_status(access.enable_status)}\n",
    )
  }
  output.to_string()
}

///|
async fn run_channel_getaccess(
  client : @ipmi.Client,
  channel : Int32,
  user_id : Int32?,
) -> Unit {
  let records = match user_id {
    Some(id) => [client.user_record(id, channel~)]
    None => client.users(channel~, mode=@ipmi.InitialMaximum)
  }
  @io.Writer::write(@stdio.stdout, user_detail_text(records))
}
