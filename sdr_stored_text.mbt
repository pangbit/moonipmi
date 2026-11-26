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
fn SdrRecord::packed_name_field(self : SdrRecord) -> (Int32, Bytes)? {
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
  guard (code & 0xe0) == 0x80 else { return None }
  let characters = (code & 31).to_int()
  let bytes = (characters * 6 + 7) / 8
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
