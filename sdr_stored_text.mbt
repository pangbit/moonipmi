///|
/// Decode the unambiguous one-byte-per-character type-3 SDR identifier
/// for offline display (IPMI §43.15). This does not alter sensor selection
/// or choose a route. Reserved, packed and variable-width forms stay raw.
pub fn decode_sdr_latin1_name(id_type_length : Byte, raw : Bytes) -> String? {
  let length = (id_type_length & 0x1f).to_int()
  if (id_type_length & 0xe0) == 0xc0 &&
    length >= 2 &&
    length <= 16 &&
    length == raw.length() {
    stored_latin1_text(raw)
  } else {
    None
  }
}

///|
/// Display a saved §43.15/43.16 packed six-bit ASCII identifier. Its encoded
/// character count is not a byte count. Keeps routing and SDK lookup names
/// unchanged; this is not a unique name, and the record bytes stay intact.
/// The only extra-byte form accepted is zero padding to the full 16-byte
/// field on Full and Compact SDRs.
pub fn SdrRecord::stored_packed_ascii_name(self : SdrRecord) -> String? {
  guard self.packed_name_field() is Some((characters, raw)) else { return None }
  let result : Array[Char] = []
  for index in 0..<characters {
    let bit = index * 6
    let byte_at = bit / 8
    let shift = bit % 8
    let low = raw[byte_at].to_int()
    let packed = if shift > 2 { low | (raw[byte_at + 1].to_int() << 8) } else { low }
    result.push((((packed >> shift) & 63) + 0x20).unsafe_to_char())
  }
  Some(String::from_array(result))
}

///|
/// Decode the declared characters of a stored BCD Plus ID (IPMI §43.15).
pub fn SdrRecord::stored_bcd_plus_name(self : SdrRecord) -> String? {
  guard self.packed_name_field(format=BcdPlus) is Some((characters, raw)) else {
    return None
  }
  let alphabet = b"0123456789 -.:,_"
  let result : Array[Char] = []
  for i in 0..<characters {
    let byte = raw[i / 2].to_int()
    let nibble = if i % 2 == 0 { byte & 15 } else { byte >> 4 }
    result.push(alphabet[nibble].to_int().unsafe_to_char())
  }
  Some(String::from_array(result))
}

///|
priv enum SdrPackedNameFormat {
  Ascii6
  BcdPlus
}

///|
fn SdrRecord::packed_name_field(
  self : SdrRecord,
  format~ : SdrPackedNameFormat = Ascii6,
) -> (Int32, Bytes)? {
  let at = match self.record_type {
    0x01 => 42
    0x02 => 26
    0x03 => 11
    0x10 | 0x11 | 0x12 => 10
    _ => return None
  }
  let data = self.data
  guard data.length() > at else { return None }
  let code = data[at]
  let (tag, width) : (Byte, Int32) = match format {
    Ascii6 => (0x80, 6)
    BcdPlus => (0x40, 4)
  }
  guard (code & 0xe0) == tag else { return None }
  let characters = (code & 31).to_int()
  let bytes = (characters * width + 7) / 8
  guard characters != 0 && characters != 31 && bytes <= 16 else { return None }
  let size = data.length() - at - 1
  if size != bytes {
    guard (self.record_type == 1 || self.record_type == 2) &&
      size == 16 && bytes < size &&
      slice(data, at + 1 + bytes, data.length()).to_array().all(byte_ => byte_ == 0) else {
      return None
    }
  }
  Some((characters, slice(data, at + 1, at + 1 + bytes)))
}
