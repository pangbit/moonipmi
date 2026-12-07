///|
fn chassis_restore_policy_name(policy : Int32) -> String {
  match policy {
    0 => "always-off"
    1 => "previous"
    2 => "always-on"
    _ => "unknown"
  }
}

///|
async fn run_saved_restart_cause(path : String) -> Unit {
  let reply = read_local_capture(path, 5L, "saved Get System Restart Cause reply")
  let cause = @ipmi.decode_saved_restart_cause(reply)
  let description = cause.description().unwrap_or("reserved")
  @io.Writer::write(@stdio.stdout, [
    "Saved Get System Restart Cause",
    "Reported restart cause: \{description}",
    "Cause code: 0x\{cause.cause.to_byte().to_hex()}",
  ].join("\n") + "\n")
}

///|
async fn run_saved_poh_counter(path : String) -> Unit {
  let reply = read_local_capture(path, 8L, "saved Get POH Counter reply")
  let counter = @ipmi.decode_saved_poh_counter(reply)
  @io.Writer::write(@stdio.stdout, [
    "Saved Get POH Counter",
    "Power-on count: \{counter.count}",
    "Minutes per count: \{counter.minutes_per_count}",
    "Counted power-on minutes: \{counter.total_minutes()}",
  ].join("\n") + "\n")
}

///|
async fn run_saved_poh_comparison(
  first_path : String,
  second_path : String,
  same_device_in_order~ : Bool,
) -> Unit {
  let first = read_local_capture(first_path, 8L, "first saved Get POH Counter reply")
  let second = read_local_capture(second_path, 8L, "second saved Get POH Counter reply")
  let pair = @ipmi.compare_saved_poh_counters(first, second, same_device_in_order~)
  let summary = fn(report : @ipmi.PowerOnHours) {
    "\{report.count} counts, \{report.minutes_per_count} minutes per count"
  }
  let verdict = match pair.outcome {
    Difference(counts~, counted_minutes~) =>
      "Count difference: \{counts}\nCounted minute difference: \{counted_minutes}"
    DeviceOrOrderUndeclared => "Not comparable: common device and acquisition order not declared"
    ZeroMinutesPerCount => "Not comparable: zero minutes per count"
    DifferentMinutesPerCount => "Not comparable: minutes per count differ"
    CountDecreased => "Not comparable: second count is lower"
  }
  @io.Writer::write(@stdio.stdout, [
    "Saved POH counter comparison",
    "First supplied report: \{summary(pair.first)}",
    "Second supplied report: \{summary(pair.second)}",
    verdict,
  ].join("\n") + "\n")
}

///|
async fn run_saved_chassis_status(path : String, full~ : Bool) -> Unit {
  let reply = read_local_capture(path, 7L, "saved Get Chassis Status reply")
  if full {
    let status = @ipmi.decode_saved_chassis_status(reply)
    @io.Writer::write(
      @stdio.stdout,
      "Saved Get Chassis Status\n" + chassis_text(status, power_only=false),
    )
    return
  }
  let status = @ipmi.decode_saved_chassis_power_status(reply)
  let power = if status.power_on { "on" } else { "off" }
  let events = status.last_power_events.map(event => match event {
    AcFailed => "AC failed"
    OverloadShutdown => "power-down due to overload"
    FaultShutdown => "power-down due to power fault"
    OtherReported => "other reported event"
  })
  let past = if events.is_empty() { "none reported" } else { events.join(", ") }
  @io.Writer::write(@stdio.stdout, [
    "Saved Get Chassis Status",
    "Power when captured: \{power}",
    "Last power event flags: \{past}",
    "Reported policy on AC return: \{chassis_restore_policy_name(status.restore_policy)}",
  ].join("\n") + "\n")
}

///|
// ipmitool 1.8.19 prints these three commands from the same Get Chassis Status
// read. The power shortcut retains the SDK's complete-layout decoder.
fn chassis_text(status : @ipmi.ChassisStatus, power_only~ : Bool) -> String {
  let power = if status.power_on { "on" } else { "off" }
  if power_only {
    return "Chassis Power is \{power}\n"
  }
  let output = StringBuilder()
  let policy = chassis_restore_policy_name(status.restore_policy)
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
