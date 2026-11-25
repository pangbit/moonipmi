///|
fn fru_compatibility_text(declarations : Array[@ipmi.FruCompatibilityDeclaration]) -> Bytes {
  if declarations.is_empty() {
    return b"FRU image: no Base or Extended compatibility declarations\n"
  }
  let lines = ["FRU image: reported compatibility declarations, not a compatibility check\n"]
  for i, record in declarations {
    let kind = if record.kind is BaseCompatibility { "Base" } else { "Extended" }
    let vendor = [for value in record.defining_vendor_raw => value.to_hex()].join("")
    let mask = [for value in record.range_mask_raw => value.to_hex()].join("")
    let start = if record.start_code() is Some(code) {
      "0x" + code.to_hex()
    } else {
      "unrecognized (raw 0x" + record.start_code_raw.to_hex() + ")"
    }
    lines.append([
      "  \{i + 1}: \{kind}\n",
      "    Defining Vendor (raw): \{vendor}\n",
      "    Entity ID            : 0x\{record.entity_id.to_hex()}\n",
      "    Compatibility Base   : 0x\{record.base_code.to_hex()}\n",
      "    Start Code           : \{start}\n",
      "    Range Mask (raw)     : \{mask}\n",
    ])
  }
  @utf8.encode(lines.join(""))
}
