///|
fn fru_system_guid_text(guids : Array[@ipmi.FruSystemGuid]) -> Bytes {
  if guids.is_empty() {
    return b"FRU image: no SMBIOS System Unique ID records\n"
  }
  let lines = ["FRU image: SMBIOS System Unique ID declarations (not asset identity)\n"]
  for i, guid in guids {
    let status = match guid.status() {
      FruGuidDeclared => "declared value"
      FruGuidNotPresent => "not present placeholder"
      FruGuidUnset => "unset placeholder"
    }
    let raw = [for value in guid.raw => value.to_hex()].join("")
    lines.push("  \{i + 1}: \{status} (raw \{raw})\n")
  }
  @utf8.encode(lines.join(""))
}
