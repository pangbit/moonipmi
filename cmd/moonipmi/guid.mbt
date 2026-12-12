///|
extern "C" fn utc_year() -> Int32 = "moonipmi_utc_year"

///|
#borrow(out)
extern "C" fn guid_timestamp_ffi(
  seconds : Int64,
  out : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonipmi_guid_timestamp_numeric"

///|
fn guid_timestamp(seconds : Int64) -> Bytes raise {
  let out : FixedArray[Byte] = FixedArray::make(80, 0)
  let length = guid_timestamp_ffi(seconds, out, out.length())
  guard length > 0 else {
    raise CliError("GUID timestamp could not be formatted")
  }
  Bytes::from_array(out[:length])
}

///|
fn completion_text(code : Int32, uppercase_hex~ : Bool = false) -> String {
  match code {
    0 => "Command completed normally"
    0xc0 => "Node busy"
    0xc1 => "Invalid command"
    0xc2 => "Invalid command on LUN"
    0xc3 => "Timeout"
    0xc4 => "Out of space"
    0xc5 => "Reservation cancelled or invalid"
    0xc6 => "Request data truncated"
    0xc7 => "Request data length invalid"
    0xc8 => "Request data field length limit exceeded"
    0xc9 => "Parameter out of range"
    0xca => "Cannot return number of requested data bytes"
    0xcb => "Requested sensor, data, or record not found"
    0xcc => "Invalid data field in request"
    0xcd => "Command illegal for specified sensor or record type"
    0xce => "Command response could not be provided"
    0xcf => "Cannot execute duplicated request"
    0xd0 => "SDR Repository in update mode"
    0xd1 => "Device firmeware in update mode"
    0xd2 => "BMC initialization in progress"
    0xd3 => "Destination unavailable"
    0xd4 => "Insufficient privilege level"
    0xd5 => "Command not supported in present state"
    0xd6 => "Cannot execute command, command disabled"
    0xff => "Unspecified error"
    _ => {
      let hex = code.to_byte().to_hex()
      let formatted = if uppercase_hex { hex.to_upper() } else { hex }
      "Unknown (0x\{formatted})"
    }
  }
}

///|
fn guid_version_text(version : Int32) -> String {
  let versions = [
    "Unknown/unsupported", "Time-based", "DCE Security with POSIX UIDs (not for IPMI)",
    "Name-based using MD5", "Random or pseudo-random", "Name-based using SHA-1",
  ]
  versions[version]
}

///|
async fn run_guid(client : @ipmi.Client, mode : String) -> Int32 {
  let mode = if ["rfc", "smbios", "ipmi", "auto", "dump"].contains(mode) {
    mode
  } else {
    "auto"
  }
  let response = client.system_guid_response()
  if response.completion_code != 0 {
    @io.Writer::write(@stdio.stderr,
      "IPMI command failed: \{completion_text(response.completion_code, uppercase_hex=true)}\n",
    )
    return 1
  }
  if response.data.length() != 16 {
    @io.Writer::write(@stdio.stderr, "Unexpected data length received.\n")
    return 1
  }
  let guid = response.system_guid()
  let decoded = match mode {
    "rfc" => guid.decode(Rfc4122)
    "smbios" => guid.decode(Smbios)
    "ipmi" => guid.decode(Ipmi)
    "dump" => guid.decode(Dump)
    _ => guid.detect(utc_year())
  }
  if decoded.encoding == Dump {
    @io.Writer::write(@stdio.stdout, "System GUID   : \{decoded.value}\n")
    return 0
  }
  guard decoded.version is Some(version) else {
    raise CliError("GUID version is missing")
  }
  let output = StringBuilder()
  output.write_string("System GUID   : \{decoded.value}\n")
  if mode == "auto" {
    let encoding = match decoded.encoding {
      Ipmi => "IPMI"
      Rfc4122 => "RFC4122"
      Smbios => "SMBIOS"
      Dump => "Unknown (data dumped)"
    }
    output.write_string("GUID Encoding : \{encoding}")
    if decoded.encoding != Ipmi {
      output.write_string(" (WARNING: IPMI Specification violation!)")
    }
    output.write_string("\n")
  }
  output.write_string("GUID Version  : \{guid_version_text(version)}")
  if version == 0 {
    output.write_string(" (\{decoded.raw_version.unwrap_or(0)})\n")
  } else {
    output.write_string("\n")
  }
  match decoded.unix_seconds {
    Some(seconds) => {
      output.write_string("Timestamp     : ")
      @io.Writer::write(@stdio.stdout,
        @utf8.encode(output.to_string()) + guid_timestamp(seconds) + b"\n",
      )
    }
    None => @io.Writer::write(@stdio.stdout, @utf8.encode(output.to_string()))
  }
  0
}

///|
async fn run_controller_guid(client : @ipmi.Client) -> Unit {
  let guid = client.controller_guid()
  let raw = [ for byte_ in guid.raw => byte_.to_hex() ].join("")
  @io.Writer::write(@stdio.stdout, "Controller GUID (raw): \{raw}\n")
}
