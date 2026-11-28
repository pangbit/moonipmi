///|
let channel_medium_names : Array[String] = [
  "reserved", "IPMB (I2C)", "ICMB v1.0", "ICMB v0.9", "802.3 LAN", "Serial/Modem",
  "Other LAN", "PCI SMBus", "SMBus v1.0/v1.1", "SMBus v2.0", "USB 1.x", "USB 2.x",
  "System Interface",
]

///|
fn channel_unknown(value : Int32) -> String {
  "Unknown (0x" + value.to_string(radix=16).pad_start(2, '0').to_upper() + ")"
}

///|
fn channel_medium(value : Int32) -> String {
  if value >= 0 && value < channel_medium_names.length() {
    channel_medium_names[value]
  } else {
    channel_unknown(value)
  }
}

///|
fn channel_protocol(value : Int32) -> String {
  match value {
    0 | 3 => "reserved"
    1 => "IPMB-1.0"
    2 => "ICMB-1.0"
    4 => "IPMI-SMBus"
    5 => "KCS"
    6 => "SMIC"
    7 => "BT-10"
    8 => "BT-15"
    9 => "TMode"
    28 => "OEM 1"
    29 => "OEM 2"
    30 => "OEM 3"
    31 => "OEM 4"
    _ => channel_unknown(value)
  }
}

///|
fn channel_access_text(
  output : StringBuilder,
  title : String,
  access : @ipmi.ChannelAccess,
) -> Unit {
  output.write_string("  " + title + "\n")
  for
    (label, enabled) in [
      ("Alerting", access.alerting_enabled),
      ("Per-message Auth", access.per_message_auth_enabled),
      ("User Level Auth", access.user_level_auth_enabled),
    ] {
    output.write_string(
      "    " +
      label.pad_end(20, ' ') +
      ": " +
      (if enabled { "enabled" } else { "disabled" }) +
      "\n",
    )
  }
  let mode = match access.access_mode {
    0 => "disabled"
    1 => "pre-boot only"
    2 => "always available"
    3 => "shared"
    _ => "unknown"
  }
  output.write_string("    Access Mode         : \{mode}\n")
}

///|
fn channel_info_text(
  info : @ipmi.ChannelInfo,
  active : @ipmi.ChannelAccess?,
  persistent : @ipmi.ChannelAccess?,
) -> String {
  let output = StringBuilder()
  let support = match info.session_support {
    0 => "session-less"
    1 => "single-session"
    2 => "multi-session"
    _ => "session-based"
  }
  output.write_string(
    "Channel 0x\{info.channel.to_string(radix=16)} info:\n" +
    "  Channel Medium Type   : \{channel_medium(info.medium)}\n" +
    "  Channel Protocol Type : \{channel_protocol(info.protocol)}\n" +
    "  Session Support       : \{support}\n" +
    "  Active Session Count  : \{info.active_sessions}\n" +
    "  Protocol Vendor ID    : \{info.vendor_id}\n",
  )
  if active is Some(access) {
    channel_access_text(output, "Volatile(active) Settings", access)
  }
  if persistent is Some(access) {
    channel_access_text(output, "Non-Volatile Settings", access)
  }
  output.to_string()
}

///|
async fn run_channel_info(client : @ipmi.Client, channel : Int32) -> Unit {
  let info = client.channel_info(channel~)
  if info.medium == 4 || info.medium == 6 {
    let active = client.channel_access(@ipmi.Volatile, channel=info.channel)
    let persistent = client.channel_access(
      @ipmi.NonVolatile,
      channel=info.channel,
    )
    @io.Writer::write(@stdio.stdout, channel_info_text(info, Some(active), Some(persistent)))
  } else {
    @io.Writer::write(@stdio.stdout, channel_info_text(info, None, None))
  }
}

///|
let channel_auth_names : Array[String] = [
  "none", "hmac_sha1", "hmac_md5", "hmac_sha256",
]

///|
let channel_integrity_names : Array[String] = [
  "none", "hmac_sha1_96", "hmac_md5_128", "md5_128", "sha256_128",
]

///|
let channel_crypt_names : Array[String] = [
  "none", "aes_cbc_128", "xrc4_128", "xrc4_40",
]

///|
fn channel_algorithm_name(table : Array[String], value : Int32) -> String {
  if value >= 0 && value < table.length() {
    table[value]
  } else {
    channel_unknown(value)
  }
}

///|
fn channel_suites_text(
  suites : Array[@ipmi.ChannelCipherSuite],
  csv : Bool,
) -> String {
  let output = StringBuilder()
  if !csv {
    output.write_string(
      "ID   IANA    Auth Alg        Integrity Alg   Confidentiality Alg\n",
    )
  }
  for index in 0..<suites.length().min(12) {
    let suite = suites[index]
    let iana = match suite.iana {
      Some(0) | None => "N/A"
      Some(value) => value.to_string(radix=16).pad_start(6, '0')
    }
    let authentication = channel_algorithm_name(
      channel_auth_names,
      suite.authentication,
    )
    let integrity = channel_algorithm_name(
      channel_integrity_names,
      suite.integrity,
    )
    let confidentiality = channel_algorithm_name(
      channel_crypt_names,
      suite.confidentiality,
    )
    if csv {
      output.write_string(
        "\{suite.suite_id},\{iana},\{authentication},\{integrity},\{confidentiality}\n",
      )
    } else {
      output.write_string(
        suite.suite_id.to_string().pad_end(4, ' ') +
        " " +
        iana.pad_end(7, ' ') +
        " " +
        authentication.pad_end(15, ' ') +
        " " +
        integrity.pad_end(15, ' ') +
        " " +
        confidentiality.pad_end(15, ' ') +
        "\n",
      )
    }
  }
  output.to_string()
}

///|
async fn run_channel_getciphers(
  client : @ipmi.Client,
  payload : @ipmi.CipherPayload,
  channel : Int32,
  csv : Bool,
) -> Unit {
  let suites = client.channel_cipher_suites(payload, channel~)
  @io.Writer::write(@stdio.stdout, channel_suites_text(suites.suites, csv))
}
