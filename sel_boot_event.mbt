///|
/// Standard boot, base OS installation and OS stop categories. No present
/// condition or auxiliary boot source or restart data is inferred.
fn boot_event_description(sensor_type : Int32, offset : Int32) -> String? {
  let labels = match sensor_type {
    0x1d => [
      "Boot initiated by power-up",
      "Boot initiated by hard reset",
      "Boot initiated by warm reset",
      "User requested network boot (PXE)",
      "Automatic diagnostic boot",
      "Hard reset initiated by OS or runtime software",
      "Warm reset initiated by OS or runtime software",
      "System restart reported",
    ]
    0x1e => [
      "No boot media found",
      "Non-bootable floppy in drive",
      "No PXE server found",
      "Invalid boot sector reported",
      "Boot-source selection timed out",
    ]
    0x1f => [
      "Boot completed from drive A:",
      "Boot completed from drive C:",
      "Network boot (PXE) completed",
      "Diagnostic boot completed",
      "Boot completed from CD-ROM",
      "Boot completed from ROM",
      "Boot completed; source unspecified",
      "Base OS or hypervisor installation started",
      "Base OS or hypervisor installation completed",
      "Base OS or hypervisor installation abandoned",
      "Base OS or hypervisor installation failed",
    ]
    0x20 => [
      "Critical OS stop during startup",
      "Critical OS stop during runtime",
      "Graceful OS stop; system stayed powered",
      "Graceful shutdown by the OS",
      "Soft shutdown initiated by platform event filtering",
      "Local agent did not complete the graceful shutdown request",
    ]
    _ => return None
  }
  labels.get(offset)
}
