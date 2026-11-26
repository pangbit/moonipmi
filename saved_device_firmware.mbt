///|
/// Firmware fields reported by Get Device ID (§20.1). The four optional
/// auxiliary bytes retain their reported order and device-specific meaning.
pub struct ReportedFirmwareRevision {
  major : Int32
  minor_bcd : Byte
  auxiliary : Bytes?
}

///|
pub struct SavedFirmwareComparison {
  before : ReportedFirmwareRevision
  after : ReportedFirmwareRevision
}

///|
pub fn SavedFirmwareComparison::revision_differs(self : SavedFirmwareComparison) -> Bool {
  self.before.major != self.after.major || self.before.minor_bcd != self.after.minor_bcd
}

///|
/// A difference includes a change in whether the auxiliary field was reported.
pub fn SavedFirmwareComparison::auxiliary_report_differs(self : SavedFirmwareComparison) -> Bool {
  self.before.auxiliary != self.after.auxiliary
}

///|
fn saved_device_firmware(reply : Bytes) -> ReportedFirmwareRevision raise ProtocolError {
  guard reply.length() >= 3 && reply.length() <= 18 && reply[0] == 0x1c && reply[1] == 0x01 else {
    raise invalid("expected a saved direct LUN-0 Get Device ID reply")
  }
  let device = Response::{
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }.device_id()
  {
    major: device.firmware_major,
    minor_bcd: device.firmware_minor_bcd.to_byte(),
    auxiliary: device.auxiliary_firmware,
  }
}

///|
/// Compare two saved direct replies in the order supplied by the caller.
/// The caller supplies the common-device declaration independently of the files.
pub fn compare_saved_device_firmware(
  before_reply : Bytes,
  after_reply : Bytes,
  same_device~ : Bool,
) -> SavedFirmwareComparison raise ProtocolError {
  guard same_device else { raise invalid("declare that both firmware reports are from the same device") }
  let before = saved_device_firmware(before_reply)
  let after = saved_device_firmware(after_reply)
  { before, after }
}
