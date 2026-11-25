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
