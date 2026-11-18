///|
// ipmitool 1.8.19 prints these three commands from the same Get Chassis Status
// read. The power shortcut retains the SDK's complete-layout decoder.
fn chassis_text(status : @ipmi.ChassisStatus, power_only~ : Bool) -> String {
  let power = if status.power_on { "on" } else { "off" }
  if power_only {
    return "Chassis Power is \{power}\n"
  }
  let output = StringBuilder()
  let policy = match status.restore_policy {
    0 => "always-off"
    1 => "previous"
    2 => "always-on"
    _ => "unknown"
  }
  for
    (label, value) in [
      ("System Power", power),
      ("Power Overload", status.power_overload.to_string()),
      (
        "Power Interlock",
        if status.power_interlock {
          "active"
        } else {
          "inactive"
        },
      ),
      ("Main Power Fault", status.power_fault.to_string()),
      ("Power Control Fault", status.power_control_fault.to_string()),
      ("Power Restore Policy", policy),
    ] {
    output.write_string("\{label.pad_end(21, ' ')}: \{value}\n")
  }
  output.write_string("Last Power Event     : ")
  // The first four labels have trailing spaces; the last label does not.
  for
    bit, label in ["ac-failed ", "overload ", "interlock ", "fault ", "command"] {
    if (status.last_power_event & (1 << bit)) != 0 {
      output.write_string(label)
    }
  }
  output.write_string("\n")
  for
    (label, value) in [
      (
        "Chassis Intrusion",
        if status.intrusion_active() {
          "active"
        } else {
          "inactive"
        },
      ),
      (
        "Front-Panel Lockout",
        if status.front_panel_lockout() {
          "active"
        } else {
          "inactive"
        },
      ),
      ("Drive Fault", status.drive_fault().to_string()),
      ("Cooling/Fan Fault", status.cooling_fan_fault().to_string()),
    ] {
    output.write_string("\{label.pad_end(21, ' ')}: \{value}\n")
  }
  match status.front_panel_buttons {
    None => ()
    Some(0) => output.write_string("Front Panel Control  : none\n")
    Some(buttons) => {
      for bit, name in ["Sleep", "Diag", "Reset", "Power"] {
        let label = "\{name} Button Disable"
        let allowed = if (buttons & (0x80 >> bit)) != 0 {
          "allowed"
        } else {
          "not allowed"
        }
        output.write_string("\{label.pad_end(21, ' ')}: \{allowed}\n")
      }
      for bit, name in ["Sleep", "Diag", "Reset", "Power"] {
        let label = "\{name} Button Disabled"
        let disabled = (buttons & (8 >> bit)) != 0
        output.write_string("\{label.pad_end(21, ' ')}: \{disabled}\n")
      }
    }
  }
  output.to_string()
}

///|
fn power_policies_text(policies : @ipmi.PowerRestorePolicies) -> String {
  let output = StringBuilder()
  output.write_string("Supported chassis power policy:  ")
  if policies.always_off {
    output.write_string("always-off ")
  }
  if policies.always_on {
    output.write_string("always-on ")
  }
  if policies.previous {
    output.write_string("previous")
  }
  output.write_string("\n")
  output.to_string()
}

///|
fn restart_cause_text(cause : @ipmi.RestartCause) -> String {
  let description = match cause.description() {
    Some(description) => description
    None => "Unknown (0x\{cause.cause.to_byte().to_hex().to_upper()})"
  }
  "System restart cause: \{description}\n"
}
