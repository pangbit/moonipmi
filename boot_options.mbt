///|
/// One Get System Boot Options response. `version` retains the complete byte,
/// including reserved bits. `raw` includes both header bytes and all data.
#derive(Eq, @debug.Debug)
pub struct BootParameter {
  version : Int32
  parameter : Int32
  invalid : Bool
  data : Bytes
  raw : Bytes
}

///|
pub extend BootParameter with Eq::{equal, not_equal}

///|
pub extend BootParameter with @debug.Debug::{to_repr}

///|
/// Decode the response header without guessing a parameter-specific layout.
/// Unknown version/parameter values and invalid/locked data remain available.
pub fn Response::boot_parameter(
  self : Response,
) -> BootParameter raise ProtocolError {
  let raw = command_data(self, "Get System Boot Options")
  guard raw.length() >= 2 else {
    raise invalid("Boot parameter must contain two header bytes")
  }
  {
    version: raw[0].to_int(),
    parameter: raw[1].to_int() & 127,
    invalid: (raw[1].to_int() & 128) != 0,
    data: slice(raw, 2, raw.length()),
    raw,
  }
}

///|
/// Read one parameter with no writes or acknowledgement. Like ipmitool 1.8.19,
/// clear the parameter selector's reserved high bit; selectors are unsigned bytes.
/// The command requires Operator in the specification. Existing User privilege
/// is unchanged, so a BMC may reject this read as insufficient privilege.
pub async fn Client::boot_parameter(
  self : Client,
  parameter : Byte,
  set_selector~ : Byte = 0,
  block_selector~ : Byte = 0,
) -> BootParameter {
  self
  .exchange(
    0,
    9,
    Bytes::from_array([
      (parameter.to_int() & 127).to_byte(),
      set_selector,
      block_selector,
    ]),
  )
  .boot_parameter()
}

///|
/// Reported Boot Flags (parameter 5), not instructions to change boot behavior.
/// Numeric selectors preserve reserved values; `raw` retains all parameter data.
#derive(Eq, @debug.Debug)
pub struct BootFlags {
  valid : Bool
  persistent : Bool
  efi : Bool
  clear_cmos : Bool
  keyboard_locked : Bool
  boot_device : Int32
  screen_blank : Bool
  reset_locked : Bool
  power_button_locked : Bool
  bios_verbosity : Int32
  force_progress_event_traps : Bool
  bypass_user_password : Bool
  sleep_button_locked : Bool
  console_redirection : Int32
  bios_shared_mode : Bool
  bios_mux_override : Int32
  device_instance : Int32
  raw : Bytes
}

///|
pub extend BootFlags with Eq::{equal, not_equal}

///|
pub extend BootFlags with @debug.Debug::{to_repr}

///|
/// Decode all five specified bytes. Extra bytes and reserved bits stay in `raw`.
///
/// ```mbt check
/// test {
///   let response = @moonipmi.decode_response(
///     b"\x81\x04\x7b\x20\x00\x09\x00\x01\x05\x80\x04\x00\x00\x00\x4d", 0, 9, 0,
///   )
///   let flags = response.boot_parameter().boot_flags()
///   assert_eq(flags.valid, true)
///   assert_eq(flags.boot_device, 1) // PXE, reported only
/// }
/// ```
pub fn BootParameter::boot_flags(
  self : BootParameter,
) -> BootFlags raise ProtocolError {
  guard self.parameter == 5 else {
    raise invalid("Boot Flags require parameter 5")
  }
  let d = self.data
  guard d.length() >= 5 else {
    raise invalid("Boot Flags must contain at least 5 bytes")
  }
  {
    valid: (d[0].to_int() & 128) != 0,
    persistent: (d[0].to_int() & 64) != 0,
    efi: (d[0].to_int() & 32) != 0,
    clear_cmos: (d[1].to_int() & 128) != 0,
    keyboard_locked: (d[1].to_int() & 64) != 0,
    boot_device: (d[1].to_int() >> 2) & 15,
    screen_blank: (d[1].to_int() & 2) != 0,
    reset_locked: (d[1].to_int() & 1) != 0,
    power_button_locked: (d[2].to_int() & 128) != 0,
    bios_verbosity: (d[2].to_int() >> 5) & 3,
    force_progress_event_traps: (d[2].to_int() & 16) != 0,
    bypass_user_password: (d[2].to_int() & 8) != 0,
    sleep_button_locked: (d[2].to_int() & 4) != 0,
    console_redirection: d[2].to_int() & 3,
    bios_shared_mode: (d[3].to_int() & 8) != 0,
    bios_mux_override: d[3].to_int() & 7,
    device_instance: d[4].to_int() & 31,
    raw: d,
  }
}
