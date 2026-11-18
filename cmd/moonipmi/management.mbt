///|
// ipmitool 1.8.19 ipmi_mc_get_enables prints seven defined bits, omitting bit 4.
fn enables_text(flags : @ipmi.GlobalEnables) -> String {
  let output = StringBuilder()
  for
    (label, enabled) in [
      ("Receive Message Queue Interrupt", flags.receive_message_queue_interrupt),
      (
        "Event Message Buffer Full Interrupt",
        flags.event_message_buffer_full_interrupt,
      ),
      ("Event Message Buffer", flags.event_message_buffer),
      ("System Event Logging", flags.system_event_logging),
      ("OEM 0", flags.oem0),
      ("OEM 1", flags.oem1),
      ("OEM 2", flags.oem2),
    ] {
    output.write_string(
      "\{label.pad_end(40, ' ')} : \{if enabled { "enabled" } else { "disabled" }}\n",
    )
  }
  output.to_string()
}

///|
// ipmi_mc_get_watchdog: retain both raw flag bytes and the reference one-decimal
// countdown format. Unsigned 16-bit tenths fit exactly in the reference double.
fn watchdog_text(timer : @ipmi.WatchdogTimer) -> String {
  let output = StringBuilder()
  output.write_string(
    "Watchdog Timer Use:     \{timer.timer_use_description()} (0x\{timer.raw[0].to_hex()})\n",
  )
  output.write_string(
    "Watchdog Timer Is:      \{if timer.running { "Started/Running" } else { "Stopped" }}\n",
  )
  output.write_string(
    "Watchdog Timer Logging: \{if timer.logging_enabled { "On" } else { "Off" }}\n",
  )
  output.write_string(
    "Watchdog Timer Action:  \{timer.timeout_action_description()} (0x\{timer.raw[1].to_hex()})\n",
  )
  output.write_string(
    "Pre-timeout interrupt:  \{timer.pre_timeout_interrupt_description()}\n",
  )
  output.write_string(
    "Pre-timeout interval:   \{timer.pre_timeout_seconds} seconds\n",
  )
  output.write_string(
    "Timer Expiration Flags: \{if timer.expiration_flags == 0 { "None " } else { "" }}(0x\{timer.raw[3].to_hex()})\n",
  )
  for
    bit, label in [
      "Reserved", "BIOS FRB2", "BIOS/POST", "OS Load", "SMS/OS", "OEM", "Reserved",
      "Reserved",
    ] {
    if (timer.expiration_flags & (1 << bit)) != 0 {
      output.write_string("                        * \{label}\n")
    }
  }
  let initial = timer.initial_countdown_tenths
  let present = timer.present_countdown_tenths
  output.write_string(
    "Initial Countdown:      \{initial / 10}.\{initial % 10} sec\n",
  )
  output.write_string(
    "Present Countdown:      \{present / 10}.\{present % 10} sec\n",
  )
  output.to_string()
}
