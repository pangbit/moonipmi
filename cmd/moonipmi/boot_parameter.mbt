///|
fn boot_parameter_header(parameter : @ipmi.BootParameter) -> String {
  let state = if parameter.invalid {
    "invalid/locked"
  } else {
    "valid/unlocked"
  }
  let data = [ for byte in parameter.data => byte.to_hex() ].join("")
  "Boot parameter version: \{parameter.version}\nBoot parameter \{parameter.parameter} is \{state}\nBoot parameter data: \{data}\n"
}

///|
// These are reports of stored state. No state, scan or acknowledgement is set.
fn boot_parameter_text(
  parameter : @ipmi.BootParameter,
  requested : Byte,
  names~ : Map[UInt32, Bytes] = Map([]),
) -> Bytes raise {
  if requested == b'\x07' {
    return boot_mailbox_text(parameter, names)
  }
  if requested == b'\x05' {
    return @utf8.encode(boot_flags_text(parameter))
  }
  if requested == b'\x06' {
    return boot_initiator_text(parameter)
  }
  guard parameter.parameter == requested.to_int() else {
    raise CliError(
      "boot parameter response does not match the requested layout",
    )
  }
  let data = parameter.data
  let required = if requested == b'\x04' { 2 } else { 1 }
  guard data.length() >= required else {
    raise CliError("boot parameter data is incomplete")
  }
  let output = StringBuilder()
  output.write_string(boot_parameter_header(parameter))
  match requested.to_int() {
    0 => {
      let state = match data[0].to_int() & 3 {
        0 => "set complete"
        1 => "set in progress"
        2 => "commit write"
        _ => "error, reserved bit"
      }
      output.write_string(" Set In Progress : \{state}\n")
    }
    1 => {
      let selector = data[0].to_int()
      let text = if selector == 0 {
        "unspecified"
      } else {
        selector.to_string()
      }
      output.write_string(" Service Partition Selector : \{text}\n")
    }
    2 => {
      let flags = data[0].to_int() & 3
      output.write_string(" Service Partition Scan :\n")
      if flags == 0 {
        output.write_string("     No flag set\n")
      } else {
        if (flags & 1) != 0 {
          output.write_string("     - Request BIOS to scan\n")
        }
        if (flags & 2) != 0 {
          output.write_string("     - Service Partition Discovered\n")
        }
      }
    }
    3 | 4 => {
      let acknowledge = requested == b'\x04'
      let flags = data[if acknowledge { 1 } else { 0 }].to_int() & 31
      output.write_string(
        if acknowledge {
          " Boot Info Acknowledge :\n"
        } else {
          " BMC boot flag valid bit clearing :\n"
        },
      )
      if flags == 0 {
        output.write_string("     No flag set\n")
      } else {
        let labels = if acknowledge {
          ["OEM", "SMS", "OS // service partition", "OS Loader", "BIOS/POST"]
        } else {
          [
            "reset/power cycle cause by PEF", "timeout", "reset/power cycle cause by watchdog",
            "push button reset // soft reset", "power up via power push button or wake event",
          ]
        }
        for index, label in labels {
          if (flags & (16 >> index)) != 0 {
            if acknowledge {
              output.write_string("    - \{label} has handled boot info\n")
            } else if index == 1 {
              output.write_string(
                "     - Don't automatically clear boot flag valid bit on timeout\n",
              )
            } else {
              output.write_string("     - Don't clear valid bit on \{label}\n")
            }
          }
        }
      }
    }
    _ => raise CliError("unsupported boot parameter layout")
  }
  @utf8.encode(output.to_string())
}
