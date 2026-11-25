///|
fn firmware_state_description(offset : Int32) -> String? {
  match offset {
    0 => Some("Firmware/POST error")
    1 => Some("Firmware hang")
    2 => Some("Firmware progress")
    _ => None
  }
}

///|
fn firmware_error_detail(code : Byte) -> String? {
  match code {
    0x01 => Some("Firmware found no installed system memory")
    0x02 => Some("Firmware found no usable system memory")
    0x03 => Some("Unrecoverable storage device failure")
    0x04 => Some("Unrecoverable system board fault")
    0x05 => Some("Unrecoverable floppy subsystem fault")
    0x06 => Some("Unrecoverable disk controller fault")
    0x07 => Some("Unrecoverable USB or PS/2 keyboard fault")
    0x08 => Some("No removable boot media located")
    0x09 => Some("Unrecoverable graphics controller fault")
    0x0a => Some("No graphics device detected")
    0x0b => Some("Firmware reported BIOS ROM corruption")
    0x0c => Some("Incompatible CPU voltages on a shared supply")
    0x0d => Some("CPU speeds did not match")
    _ => None
  }
}

///|
fn firmware_stage_detail(code : Byte) -> String? {
  match code {
    0x01 => Some("Initializing memory")
    0x02 => Some("Initializing disks")
    0x03 => Some("Initializing secondary CPUs")
    0x04 => Some("Checking user credentials")
    0x05 => Some("User-entered firmware setup")
    0x06 => Some("Assigning USB resources")
    0x07 => Some("Assigning PCI resources")
    0x08 => Some("Initializing option ROMs")
    0x09 => Some("Initializing video")
    0x0a => Some("Initializing cache")
    0x0b => Some("Initializing the system management bus")
    0x0c => Some("Initializing the keyboard controller")
    0x0d => Some("Initializing an embedded or management controller")
    0x0e => Some("Attaching a dock")
    0x0f => Some("Enabling a dock")
    0x10 => Some("Ejecting a dock")
    0x11 => Some("Disabling a dock")
    0x12 => Some("Handing off to the OS wake entry point")
    0x13 => Some("Handing off to the OS boot process")
    0x14 => Some("Initializing the system board")
    0x16 => Some("Initializing the floppy subsystem")
    0x17 => Some("Testing the keyboard")
    0x18 => Some("Testing the pointing device")
    0x19 => Some("Initializing the primary CPU")
    _ => None
  }
}

///|
/// Decode an explicitly tagged standard Firmware Progress extension.
/// This is what the saved event reported, not a current firmware diagnosis.
pub fn SelEvent::firmware_detail(self : SelEvent) -> String? {
  guard self.revision == 4 &&
    self.sensor_type == 0x0f &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 else {
    return None
  }
  let first = self.event_data[0]
  guard (first & 0xc0) == 0xc0 else { return None }
  let code = self.event_data[1]
  match first & 15 {
    0 => firmware_error_detail(code)
    1 | 2 => firmware_stage_detail(code)
    _ => None
  }
}
