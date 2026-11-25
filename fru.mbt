///|
/// A FRU type/length field. Unsupported encodings remain available in raw.
#derive(Eq, @debug.Debug)
pub struct FruField {
  encoding : Int32
  raw : Bytes
  text : String?
}

///|
pub extend FruField with Eq::{equal, not_equal}

///|
pub extend FruField with @debug.Debug::{to_repr}

///|
/// Fields retain the standard FRU positional order, followed by custom fields.
/// Manufacturing time is minutes since 1996-01-01, with zero meaning unspecified.
#derive(Eq, @debug.Debug)
pub struct FruArea {
  raw : Bytes
  fields : Array[FruField]
  language_code : Int32?
  chassis_type : Int32?
  manufacturing_minutes : Int32?
}

///|
pub extend FruArea with Eq::{equal, not_equal}

///|
pub extend FruArea with @debug.Debug::{to_repr}

///|
/// Internal-use and multirecord contents are always preserved raw.
#derive(Eq, @debug.Debug)
pub struct FruInventory {
  raw : Bytes
  chassis : FruArea?
  board : FruArea?
  product : FruArea?
  internal_use : Bytes?
  multirecord : Bytes?
}

///|
pub extend FruInventory with Eq::{equal, not_equal}

///|
pub extend FruInventory with @debug.Debug::{to_repr}

///|
/// Only readable Product Area identity text. This does not establish a slot,
/// controller, presence state, or whether two images belong to the same unit.
#derive(Eq, @debug.Debug)
pub struct FruProductIdentity {
  serial_number : String?
  asset_tag : String?
}

///|
pub extend FruProductIdentity with Eq::{equal, not_equal}

///|
pub extend FruProductIdentity with @debug.Debug::{to_repr}

///|
pub fn FruInventory::product_identity(self : FruInventory) -> FruProductIdentity {
  guard self.product is Some(product) else {
    return { serial_number: None, asset_tag: None }
  }
  let field = fn(index : Int32) {
    match product.fields.get(index) {
      Some(value) if value.text is Some(text) && !text.is_empty() => Some(text)
      _ => None
    }
  }
  { serial_number: field(4), asset_tag: field(5) }
}

///|
fn fru_sum(data : Bytes, start : Int32, end : Int32) -> Int32 {
  let mut sum = 0
  for i in start..<end {
    sum = (sum + data[i].to_int()) & 255
  }
  sum
}

///|
fn fru_packed_ascii(raw : Bytes) -> String {
  let chars : Array[Char] = []
  for start = 0; start < raw.length(); start = start + 3 {
    // The reference zero-fills a short final group.
    let mut packed = 0
    for i in 0..<(raw.length() - start).min(3) {
      packed = packed | (raw[start + i].to_int() << (8 * i))
    }
    for i in 0..<4 {
      let code = (packed >> (6 * i)) & 0x3f
      chars.push((code + 0x20).unsafe_to_char())
    }
  }
  String::from_array(chars)
}

///|
fn fru_bcd_plus(raw : Bytes) -> String {
  let alphabet = b"0123456789 -.:,_"
  let chars : Array[Char] = []
  for value in raw {
    let byte = value.to_int()
    chars.push(alphabet[byte >> 4].to_int().unsafe_to_char())
    chars.push(alphabet[byte & 15].to_int().unsafe_to_char())
  }
  String::from_array(chars)
}

///|
fn fru_area(
  data : Bytes,
  start : Int32,
  limit : Int32,
  kind : Int32,
) -> FruArea raise ProtocolError {
  guard limit - start >= 2 && data[start] == 1 else {
    raise invalid("invalid FRU area format")
  }
  let length = data[start + 1].to_int() * 8
  let first_field = if kind == 3 { 6 } else { 3 }
  guard length >= 8 && length <= limit - start else {
    raise invalid("FRU area exceeds boundary")
  }
  let end = start + length
  guard fru_sum(data, start, end) == 0 else {
    raise invalid("invalid FRU area checksum")
  }
  let language = if kind == 2 { None } else { Some(data[start + 2].to_int()) }
  let fields : Array[FruField] = []
  let mut at = start + first_field
  let mut terminated = false
  while at < end - 1 {
    let code = data[at].to_int()
    at += 1
    if code == 0xc1 {
      terminated = true
      break
    }
    let length = code & 63
    guard length <= end - 1 - at else { raise invalid("truncated FRU field") }
    let raw = slice(data, at, at + length)
    let encoding = code >> 6
    let text = if encoding == 1 {
      Some(fru_bcd_plus(raw))
    } else if encoding == 2 {
      Some(fru_packed_ascii(raw))
    } else if encoding == 3 &&
      (language == None || language == Some(0)) &&
      raw.to_array().all(b => b >= 0x20 && b <= 0x7e) {
      Some(
        String::from_array(raw.to_array().map(b => b.to_int().unsafe_to_char())),
      )
    } else {
      None
    }
    fields.push({ encoding, raw, text, })
    at += length
  }
  guard terminated else { raise invalid("missing FRU area terminator") }
  let required_fields = if kind == 2 { 2 } else if kind == 3 { 5 } else { 7 }
  guard fields.length() >= required_fields else {
    raise invalid("missing required FRU fields")
  }
  for i in at..<(end - 1) {
    guard data[i] == 0 else { raise invalid("nonzero FRU area padding") }
  }
  {
    raw: slice(data, start, end),
    fields,
    language_code: language,
    chassis_type: if kind == 2 {
      Some(data[start + 2].to_int())
    } else {
      None
    },
    manufacturing_minutes: if kind == 3 {
      Some(
        data[start + 3].to_int() |
        (data[start + 4].to_int() << 8) |
        (data[start + 5].to_int() << 16),
      )
    } else {
      None
    },
  }
}

///|
fn fru_multirecord(
  data : Bytes,
  start : Int32,
  end : Int32,
  visit : (Int32, Int32, Int32) -> Unit raise ProtocolError,
) -> Unit raise ProtocolError {
  let mut at = start
  while at < end {
    guard end - at >= 5 else {
      raise invalid("truncated FRU multirecord header")
    }
    let flags = data[at + 1].to_int()
    guard (flags & 0x7f) == 2 else {
      raise invalid("unsupported FRU multirecord format")
    }
    guard fru_sum(data, at, at + 5) == 0 else {
      raise invalid("invalid FRU multirecord header checksum")
    }
    let length = data[at + 2].to_int()
    guard length <= end - at - 5 else {
      raise invalid("truncated FRU multirecord payload")
    }
    guard (
        (fru_sum(data, at + 5, at + 5 + length) + data[at + 3].to_int()) & 255
      ) ==
      0 else {
      raise invalid("invalid FRU multirecord payload checksum")
    }
    visit(data[at].to_int(), at + 5, at + 5 + length)
    at += 5 + length
    if (flags & 0x80) != 0 {
      return
    }
  }
  raise invalid("missing FRU multirecord end marker")
}

///|
/// Selected advertised capabilities from a FRU Power Supply Information record.
/// These describe stored inventory, not live consumption or health.
#derive(Eq, @debug.Debug)
pub struct FruPowerSupply {
  capacity_watts : Int32
  peak_va : Int32?
  peak_watts : Int32?
  peak_hold_seconds : Int32?
  hot_swap : Bool
}

///|
pub extend FruPowerSupply with Eq::{equal, not_equal}

///|
pub extend FruPowerSupply with @debug.Debug::{to_repr}

///|
/// Decode MultiRecord revision-2, type-0x00 power supply data in record order.
/// Other record types remain opaque. An absent area or type yields no entries.
pub fn FruInventory::power_supplies(
  self : FruInventory,
) -> Array[FruPowerSupply] raise ProtocolError {
  let result : Array[FruPowerSupply] = []
  guard self.multirecord is Some(data) else { return result }
  fru_multirecord(data, 0, data.length(), fn(kind, start, end) raise ProtocolError {
    if kind == 0 {
      // FRU Information Storage Definition rev. 1.3, Table 18-1.
      guard end - start == 24 else {
        raise invalid("invalid FRU Power Supply Information record length")
      }
      let va = u16(data, start + 2)
      let peak = u16(data, start + 18)
      result.push({
        capacity_watts: u16(data, start) & 0xfff,
        peak_va: if va == 0xffff { None } else { Some(va) },
        peak_watts: if (peak & 0xfff) == 0xfff { None } else { Some(peak & 0xfff) },
        peak_hold_seconds: if (peak & 0xfff) == 0xfff { None } else { Some(peak >> 12) },
        hot_swap: (data[start + 17] & 8) != 0,
      })
    }
  })
  result
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum FruPowerRailKind {
  DcOutput
  ExtendedDcOutput
  DcLoad
  ExtendedDcLoad
}

///|
pub extend FruPowerRailKind with Eq::{equal, not_equal}

///|
pub extend FruPowerRailKind with @debug.Debug::{to_repr}

///|
fn fru_power_rail_kind(code : Int32) -> FruPowerRailKind? {
  match code {
    1 => Some(DcOutput)
    2 => Some(DcLoad)
    9 => Some(ExtendedDcOutput)
    10 => Some(ExtendedDcLoad)
    _ => None
  }
}

///|
/// An advertised rail rating, not a sensor reading. Number zero in the FRU
/// is unknown. A standby flag exists only for output records.
#derive(Eq, @debug.Debug)
pub struct FruPowerRail {
  kind : FruPowerRailKind
  number : Int32?
  standby : Bool?
  nominal_mv : Int32
  ripple_mv : Int32
  min_current_ma : Int32
  max_current_ma : Int32
}

///|
pub extend FruPowerRail with Eq::{equal, not_equal}

///|
pub extend FruPowerRail with @debug.Debug::{to_repr}

///|
/// Read DC Output, DC Load and extended variants in MultiRecord order.
/// Current ranges use normalized milliamps and nominal voltages signed mV.
/// The original voltage-limit data remains available in the raw MultiRecord.
pub fn FruInventory::power_rails(
  self : FruInventory,
) -> Array[FruPowerRail] raise ProtocolError {
  let result : Array[FruPowerRail] = []
  guard self.multirecord is Some(data) else { return result }
  fru_multirecord(data, 0, data.length(), fn(code, at, end) raise ProtocolError {
    guard fru_power_rail_kind(code) is Some(kind) else { return }
    // FRU Information Storage Definition rev. 1.3, sections 18.2 and 18.3.
    guard end - at == 13 else {
      raise invalid("invalid FRU DC rail record length")
    }
    let flags = data[at].to_int()
    let number = flags & 15
    let unit = if kind is ExtendedDcOutput || kind is ExtendedDcLoad {
      if (flags & 16) == 0 { 10 } else { 100 }
    } else {
      1
    }
    let volts = u16(data, at + 1)
    result.push({
      kind,
      number: if number == 0 { None } else { Some(number) },
      standby: if kind is DcOutput || kind is ExtendedDcOutput {
        Some((flags & 128) != 0)
      } else {
        None
      },
      nominal_mv: (if volts >= 0x8000 { volts - 0x10000 } else { volts }) * 10,
      ripple_mv: u16(data, at + 7),
      min_current_ma: u16(data, at + 9) * unit,
      max_current_ma: u16(data, at + 11) * unit,
    })
  })
  result
}

///|
/// Decode a complete byte-addressed FRU image after validating its framing and
/// checksums. Text is available for BCD Plus, packed 6-bit ASCII, and printable
/// type-3 ASCII in chassis or language-code-zero areas.
pub fn decode_fru_inventory(data : Bytes) -> FruInventory raise ProtocolError {
  guard data.length() >= 8 else { raise invalid("truncated FRU common header") }
  guard data[0] == 1 && data[6] == 0 else {
    raise invalid("unsupported FRU common header format")
  }
  guard fru_sum(data, 0, 8) == 0 else {
    raise invalid("invalid FRU common header checksum")
  }
  let offsets = [0, 0, 0, 0, 0, 0]
  for i in 1..<6 {
    offsets[i] = data[i].to_int() * 8
    guard offsets[i] == 0 || (offsets[i] >= 8 && offsets[i] < data.length()) else {
      raise invalid("FRU area offset out of bounds")
    }
    for j in 1..<i {
      guard offsets[i] == 0 || offsets[i] != offsets[j] else {
        raise invalid("overlapping FRU area offsets")
      }
    }
  }
  let mut chassis = None
  let mut board = None
  let mut product = None
  let mut internal_use = None
  let mut multirecord = None
  for i in 1..<6 {
    let start = offsets[i]
    if start == 0 {
      continue
    }
    let mut end = data.length()
    for j in 1..<6 {
      if offsets[j] > start && offsets[j] < end {
        end = offsets[j]
      }
    }
    match i {
      1 => {
        guard data[start] == 1 else {
          raise invalid("unsupported FRU internal-use format")
        }
        internal_use = Some(slice(data, start, end))
      }
      2 => chassis = Some(fru_area(data, start, end, i))
      3 => board = Some(fru_area(data, start, end, i))
      4 => product = Some(fru_area(data, start, end, i))
      _ => {
        fru_multirecord(data, start, end, (_, _, _) => ())
        multirecord = Some(slice(data, start, end))
      }
    }
  }
  { raw: data, chassis, board, product, internal_use, multirecord, }
}
