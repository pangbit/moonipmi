///|
fn boot_flags_json(flags : @ipmi.BootFlags) -> Json {
  {
    "valid": flags.valid,
    "persistent": flags.persistent,
    "efi": flags.efi,
    "clear_cmos": flags.clear_cmos,
    "keyboard_locked": flags.keyboard_locked,
    "boot_device": flags.boot_device,
    "screen_blank": flags.screen_blank,
    "reset_locked": flags.reset_locked,
    "power_button_locked": flags.power_button_locked,
    "bios_verbosity": flags.bios_verbosity,
    "force_progress_event_traps": flags.force_progress_event_traps,
    "bypass_user_password": flags.bypass_user_password,
    "sleep_button_locked": flags.sleep_button_locked,
    "console_redirection": flags.console_redirection,
    "bios_shared_mode": flags.bios_shared_mode,
    "bios_mux_override": flags.bios_mux_override,
    "device_instance": flags.device_instance,
    "raw": byte_json(flags.raw),
  }
}

///|
async fn run_boot_options_case(
  client : @ipmi.Client,
  parts : Array[StringView],
) -> Unit {
  if parts[0] == "boot-mailbox" {
    guard parts.length() == 2 else { fail("missing mailbox block selector") }
    let selector = @string.parse_int(parts[1])
    guard selector >= 0 && selector <= 255 else {
      fail("invalid mailbox block")
    }
    let block = client.boot_mailbox_block(selector.to_byte())
    let output : Json = {
      "version": block.version,
      "invalid": block.invalid,
      "block": block.block,
      "manufacturer_id": optional_int(block.manufacturer_id),
      "data": byte_json(block.data),
      "raw": byte_json(block.raw),
    }
    println(output.stringify())
    return
  }
  guard parts.length() == 4 else { fail("missing boot selectors") }
  let selectors = parts[1:].map(text => {
    let value = @string.parse_int(text)
    guard value >= 0 && value <= 255 else { fail("invalid boot selector") }
    value.to_byte()
  })
  let parameter = client.boot_parameter(
    selectors[0],
    set_selector=selectors[1],
    block_selector=selectors[2],
  )
  let output : Json = {
    "version": parameter.version,
    "parameter": parameter.parameter,
    "invalid": parameter.invalid,
    "data": byte_json(parameter.data),
    "raw": byte_json(parameter.raw),
    "flags": if parts[0] == "boot-flags" {
      boot_flags_json(parameter.boot_flags())
    } else {
      Json::null()
    },
  }
  println(output.stringify())
}
