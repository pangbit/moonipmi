///|
fn saved_firmware_comparison_json(comparison : @ipmi.SavedFirmwareComparison) -> Json {
  let report = fn(revision : @ipmi.ReportedFirmwareRevision) -> Json {
    {
      "major": revision.major,
      "minor_bcd_hex": revision.minor_bcd.to_hex(),
      "auxiliary": capture_json_nullable(revision.auxiliary.map(bytes => [ for b in bytes => b.to_int() ])),
    }
  }
  let auxiliary_status = match (comparison.before.auxiliary, comparison.after.auxiliary) {
    (Some(_), Some(_)) => if comparison.auxiliary_report_differs() { "changed" } else { "unchanged" }
    _ => "not_comparable"
  }
  {
    "schema": "moonipmi.saved-firmware-diff/v1",
    "before": report(comparison.before),
    "after": report(comparison.after),
    "revision_changed": comparison.revision_differs(),
    "auxiliary_status": auxiliary_status,
  }
}

///|
async fn run_saved_firmware_comparison(
  before_path : String,
  after_path : String,
  as_json~ : Bool,
) -> Unit {
  let before = read_local_capture(before_path, 18L, "first saved Get Device ID reply")
  let after = read_local_capture(after_path, 18L, "second saved Get Device ID reply")
  let comparison = @ipmi.compare_saved_device_firmware(before, after, same_device=true)
  if as_json {
    @io.Writer::write(@stdio.stdout, saved_firmware_comparison_json(comparison).stringify() + "\n")
    return
  }
  let lines : Array[String] = []
  if comparison.revision_differs() {
    let a = comparison.before
    let b = comparison.after
    lines.push("Reported firmware revision: \{a.major}.\{a.minor_bcd.to_hex()} -> \{b.major}.\{b.minor_bcd.to_hex()}")
  }
  if comparison.auxiliary_report_differs() {
    let render = fn(auxiliary : Bytes?) {
      match auxiliary {
        None => "not reported"
        Some(bytes) => [ for byte in bytes => byte.to_hex() ].join(" ")
      }
    }
    lines.push("Reported auxiliary revision: \{render(comparison.before.auxiliary)} -> \{render(comparison.after.auxiliary)}")
  }
  if lines.is_empty() {
    lines.push("No differences in reported firmware fields")
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}

///|
// ipmitool oemval2str searches in table order: duplicate products use the first
// name. The pinned product table contains no PICMG wildcard records.
fn product_name(manufacturer : UInt32, product : Int32) -> String {
  for (vendor, id, name) in oem_products {
    if manufacturer == vendor && product == id {
      return name
    }
  }
  let hex = product.to_string(radix=16).to_upper()
  "Unknown (0x\{if hex.length() < 2 { "0" + hex } else { hex }})"
}

///|
// Get Device ID's normal 11/15-byte layouts. Keep manufacturer-name bytes
// intact; the registry parser intentionally permits non-UTF-8 names.
fn device_info_text(
  device : @ipmi.DeviceId,
  names : Map[UInt32, Bytes],
) -> Bytes {
  let prefix = @utf8.encode(
    "Device ID                 : \{device.device_id}\nDevice Revision           : \{device.device_revision}\nFirmware Revision         : \{device.firmware_major}.\{device.firmware_minor_bcd.to_byte().to_hex()}\nIPMI Version              : \{device.ipmi_major.to_string(radix=16)}.\{device.ipmi_minor.to_string(radix=16)}\nManufacturer ID           : \{device.manufacturer_id}\nManufacturer Name         : ",
  )
  let output = StringBuilder()
  output.write_string(
    "\nProduct ID                : \{device.product_id} (0x\{(device.product_id >> 8).to_byte().to_hex()}\{device.product_id.to_byte().to_hex()})\nProduct Name              : \{product_name(device.manufacturer_id, device.product_id)}\nDevice Available          : \{if device.firmware_available { "yes" } else { "no" }}\nProvides Device SDRs      : \{if device.provides_device_sdrs { "yes" } else { "no" }}\nAdditional Device Support :\n",
  )
  for
    bit, label in [
      "Sensor Device", "SDR Repository Device", "SEL Device", "FRU Inventory Device",
      "IPMB Event Receiver", "IPMB Event Generator", "Bridge", "Chassis Device",
    ] {
    if (device.additional_device_support & (1 << bit)) != 0 {
      output.write_string("    \{label}\n")
    }
  }
  if device.auxiliary_firmware is Some(bytes) {
    output.write_string("Aux Firmware Rev Info     : \n")
    for byte in bytes {
      output.write_string("    0x\{byte.to_hex()}\n")
    }
  }
  prefix +
  iana_name(names, device.manufacturer_id.reinterpret_as_int()) +
  @utf8.encode(output.to_string())
}
