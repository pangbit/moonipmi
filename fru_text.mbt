///|
// Keep malformed strings and non-display characters raw. In particular
// never render control or explicit direction-override sequences as a name.
fn fru_display_scalar(value : Int32) -> Bool {
  value >= 0x20 &&
  !(value >= 0x7f && value <= 0x9f) &&
  !(value >= 0x2028 && value <= 0x202e) &&
  !(value >= 0x2066 && value <= 0x2069) &&
  value != 0xfeff &&
  !(value >= 0xfdd0 && value <= 0xfdef) &&
  (value & 0xffff) < 0xfffe
}

///|
fn stored_latin1_text(raw : Bytes) -> String? {
  let display : Array[Char] = []
  for byte_ in raw {
    let value = byte_.to_int()
    guard fru_display_scalar(value) else { return None }
    display.push(value.unsafe_to_char())
  }
  Some(String::from_array(display))
}

///|
fn fru_utf16le_text(raw : Bytes) -> String? {
  guard raw.length() % 2 == 0 else { return None }
  let display : Array[Char] = []
  let mut at = 0
  while at < raw.length() {
    let first = u16(raw, at)
    at += 2
    let scalar = if first >= 0xd800 && first <= 0xdbff {
      guard at < raw.length() else { return None }
      let next = u16(raw, at)
      guard next >= 0xdc00 && next <= 0xdfff else { return None }
      at += 2
      0x10000 + ((first - 0xd800) << 10) + (next - 0xdc00)
    } else if first >= 0xdc00 && first <= 0xdfff {
      return None
    } else {
      first
    }
    guard fru_display_scalar(scalar) else { return None }
    display.push(scalar.unsafe_to_char())
  }
  Some(String::from_array(display))
}

///|
fn fru_language_field(
  raw : Bytes,
  area_kind : Int32,
  field_index : Int32,
  language : Int32?,
) -> String? {
  if raw.is_empty() {
    return Some("")
  }
  // FRU §§10–13: chassis, board serial/file ID and product serial use
  // English encoding regardless of the area's declared language.
  let forced_english = area_kind == 2 ||
    (area_kind == 3 && (field_index == 2 || field_index == 4)) ||
    (area_kind == 4 && field_index == 4)
  if forced_english || language == Some(0) || language == Some(25) {
    return stored_latin1_text(raw)
  }
  guard language is Some(code) && code >= 1 && code <= 136 else {
    return None
  }
  fru_utf16le_text(raw)
}
