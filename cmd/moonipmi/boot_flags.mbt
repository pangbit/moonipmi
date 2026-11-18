///|
// Render only the parameter-5 layout, with ipmitool 1.8.19's text and spacing.
// Decode before writing so missing fields follow the existing CLI error policy.
fn boot_flags_text(parameter : @ipmi.BootParameter) -> String raise {
  let flags = parameter.boot_flags()
  let output = StringBuilder()
  output.write_string(boot_parameter_header(parameter))
  output.write_string(" Boot Flags :\n")
  output.write_string(
    "   - Boot Flag \{if flags.valid { "Valid" } else { "Invalid" }}\n",
  )
  output.write_string(
    "   - Options apply to \{if flags.persistent { "all future boots" } else { "only next boot" }}\n",
  )
  output.write_string(
    "   - BIOS \{if flags.efi { "EFI boot " } else { "PC Compatible (legacy) boot " }}\n",
  )
  for
    (enabled, label) in [
      (flags.clear_cmos, "CMOS Clear"),
      (flags.keyboard_locked, "Lock Keyboard"),
    ] {
    if enabled {
      output.write_string("   - \{label}\n")
    }
  }
  let device = match flags.boot_device {
    0 => "No override"
    1 => "Force PXE"
    2 => "Force Boot from default Hard-Drive"
    3 => "Force Boot from default Hard-Drive, request Safe-Mode"
    4 => "Force Boot from Diagnostic Partition"
    5 => "Force Boot from CD/DVD"
    6 => "Force Boot into BIOS Setup"
    7 => "Force Boot from remotely connected Floppy/primary removable media"
    8 => "Force Boot from remotely connected CD/DVD"
    9 => "Force Boot from primary remote media"
    11 => "Force Boot from remotely connected Hard-Drive"
    15 => "Force Boot from Floppy/primary removable media"
    _ => "Flag error"
  }
  output.write_string("   - Boot Device Selector : \{device}\n")
  for
    (enabled, label) in [
      (flags.screen_blank, "Screen blank"),
      (flags.reset_locked, "Lock out Reset buttons"),
      (
        flags.power_button_locked,
        "Lock out (power off/sleep request) via Power Button",
      ),
    ] {
    if enabled {
      output.write_string("   - \{label}\n")
    }
  }
  let verbosity = match flags.bios_verbosity {
    0 => "System Default"
    1 => "Request Quiet Display"
    2 => "Request Verbose Display"
    _ => "Flag error"
  }
  output.write_string("   - BIOS verbosity : \{verbosity}\n")
  for
    (enabled, label) in [
      (flags.force_progress_event_traps, "Force progress event traps"),
      (flags.bypass_user_password, "User password bypass"),
      (flags.sleep_button_locked, "Lock Out Sleep Button"),
    ] {
    if enabled {
      output.write_string("   - \{label}\n")
    }
  }
  let console = match flags.console_redirection {
    0 => "Console redirection occurs per BIOS configuration setting (default)"
    1 => "Suppress (skip) console redirection if enabled"
    2 => "Request console redirection be enabled"
    _ => "Flag error"
  }
  output.write_string("   - Console Redirection control : \{console}\n")
  if flags.bios_shared_mode {
    output.write_string("   - BIOS Shared Mode Override\n")
  }
  let mux = match flags.bios_mux_override {
    0 => "BIOS uses recommended setting of the mux at the end of POST"
    1 =>
      "Requests BIOS to force mux to BMC at conclusion of POST/start of OS boot"
    2 =>
      "Requests BIOS to force mux to system at conclusion of POST/start of OS boot"
    _ => "Flag error"
  }
  output.write_string("   - BIOS Mux Control Override : \{mux}\n")
  output.to_string()
}
