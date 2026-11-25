///|
fn version_change_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 Version Change (0x2b).
  let labels = [
    "Hardware change detected",
    "Firmware or software change detected",
    "Hardware incompatibility detected",
    "Firmware or software incompatibility detected",
    "Invalid or unsupported hardware version",
    "Invalid or unsupported firmware or software version",
    "Hardware change result reported",
    "Firmware or software change result reported",
  ]
  labels.get(offset)
}

///|
/// Reported version-change context. Known categories are not actual version
/// values, a proof of compatibility, or an inventory replacement decision.
#derive(Eq, @debug.Debug)
pub struct SelVersionChangeContext {
  change_type_code : Byte?
  successful : Bool?
}

///|
pub extend SelVersionChangeContext with Eq::{equal, not_equal}

///|
pub extend SelVersionChangeContext with @debug.Debug::{to_repr}

///|
pub fn SelVersionChangeContext::change_type_label(self : SelVersionChangeContext) -> String? {
  guard self.change_type_code is Some(code) else { return None }
  let labels = [
    "unspecified",
    "management controller device ID",
    "management controller firmware revision",
    "management controller device revision",
    "management controller manufacturer ID",
    "management controller IPMI version",
    "management controller auxiliary firmware ID",
    "management controller firmware boot block",
    "other management controller firmware",
    "system firmware (EFI or BIOS)",
    "SMBIOS",
    "operating system",
    "operating system loader",
    "service or diagnostic partition",
    "management software agent",
    "management application",
    "management middleware",
    "programmable hardware",
    "board or FRU module",
    "board or FRU component",
    "controller reports equivalent-version FRU replacement",
    "controller reports newer-version FRU replacement",
    "controller reports older-version FRU replacement",
    "board or FRU hardware configuration",
  ]
  labels.get(code.to_int())
}

///|
pub fn SelEvent::version_change_context(self : SelEvent) -> SelVersionChangeContext? {
  guard self.revision == 4 &&
    self.sensor_type == 0x2b &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 else {
    return None
  }
  let first = self.event_data[0]
  let offset = first & 0x0f
  guard offset < 8 else { return None }
  let change_type_code = if (first & 0xc0) == 0xc0 {
    Some(self.event_data[1])
  } else {
    None
  }
  let successful = if offset == 6 || offset == 7 {
    Some(!self.deassertion)
  } else {
    None
  }
  Some({ change_type_code, successful })
}
