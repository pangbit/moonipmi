///|
/// One SDR repository record, preserving unsupported record types verbatim.
/// Only SDR version 0x51 (IPMI 1.5/2.0 record format) is decoded.
#derive(Eq, @debug.Debug)
pub struct SdrRecord {
  record_id : Int32
  record_type : Int32
  data : Bytes
}

///|
pub extend SdrRecord with Eq::{equal, not_equal}

///|
pub extend SdrRecord with @debug.Debug::{to_repr}

///|
fn u16(data : Bytes, at : Int32) -> Int32 {
  data[at].to_int() | (data[at + 1].to_int() << 8)
}

///|
pub fn decode_sdr_record(data : Bytes) -> SdrRecord raise ProtocolError {
  guard data.length() >= 5 else { raise invalid("truncated SDR header") }
  guard data[2] == 0x51 else { raise invalid("unsupported SDR record version") }
  guard data.length() == 5 + data[4].to_int() else {
    raise invalid("SDR record length mismatch")
  }
  {
    record_id: u16(data, 0),
    record_type: data[3].to_int(),
    data: slice(data, 5, data.length()),
  }
}

///|
/// Decode saved SDR 0x51 headers and bodies in file order. Unknown types and
/// duplicate IDs remain in the capture; no live readings or routes are inferred.
pub fn decode_sdr_capture(
  raw : Bytes,
  max_records~ : Int32 = 4096,
) -> Array[SdrRecord] raise ProtocolError {
  guard max_records >= 1 && max_records <= 4096 else {
    raise invalid("SDR capture limit must be in 1..4096")
  }
  guard raw.length() <= max_records * 260 else {
    raise invalid("SDR capture exceeds byte limit")
  }
  let records : Array[SdrRecord] = []
  let mut at = 0
  while at < raw.length() {
    guard records.length() < max_records else {
      raise invalid("SDR capture exceeds record limit")
    }
    guard raw.length() - at >= 5 else {
      raise invalid("SDR capture has an incomplete record header")
    }
    let length = 5 + raw[at + 4].to_int()
    guard length <= raw.length() - at else {
      raise invalid("SDR capture has an incomplete record body")
    }
    records.push(decode_sdr_record(slice(raw, at, at + length)))
    at += length
  }
  records
}

///|
/// Encode up to 4096 decoded 0x51 SDRs in the supplied order, keeping opaque
/// record bodies and duplicate occurrences. An empty capture encodes to zero bytes.
pub fn encode_sdr_capture(
  records : ArrayView[SdrRecord],
) -> Bytes raise ProtocolError {
  guard records.length() <= 4096 else {
    raise invalid("SDR capture exceeds record limit")
  }
  let output = Buffer()
  for record in records {
    output.write_bytesview(record.captured_bytes()[:])
  }
  output.contents()
}

///|
/// Sensor type for a Full, Compact or Event-Only record, without reading a sensor.
pub fn SdrRecord::sensor_type(self : SdrRecord) -> Int32? raise ProtocolError {
  let offset = match self.record_type {
    1 | 2 => 7
    3 => 5
    _ => return None
  }
  guard self.data.length() > offset else {
    raise invalid("missing SDR sensor type")
  }
  Some(self.data[offset].to_int())
}

///|
/// Signed M/B and signed four-bit exponents from a Full Sensor record.
#derive(Eq, @debug.Debug)
pub struct SensorConversion {
  linearization : Int32
  m : Int32
  b : Int32
  b_exponent : Int32
  result_exponent : Int32
}

///|
pub extend SensorConversion with Eq::{equal, not_equal}

///|
pub extend SensorConversion with @debug.Debug::{to_repr}

///|
/// Get Sensor Thresholds response. Bits 0..5 of readable_mask correspond to
/// lower noncritical/critical/nonrecoverable and upper noncritical/critical/
/// nonrecoverable, respectively. Raw settings remain available without conversion.
#derive(Eq, @debug.Debug)
pub struct SensorThresholds {
  readable_mask : Int32
  lower_noncritical : Byte
  lower_critical : Byte
  lower_nonrecoverable : Byte
  upper_noncritical : Byte
  upper_critical : Byte
  upper_nonrecoverable : Byte
}

///|
pub extend SensorThresholds with Eq::{equal, not_equal}

///|
pub extend SensorThresholds with @debug.Debug::{to_repr}

///|
/// Parsed Full (1) or Compact (2) Sensor record. Unknown ID encodings preserve
/// raw_name and return no name. Use SdrRecord::sensor_instances() for resolved
/// identities from a shared Compact record.
#derive(Eq, @debug.Debug)
pub struct SdrSensor {
  record_type : Int32
  owner_id : Int32
  owner_lun : Int32
  owner_channel : Int32
  number : Byte
  entity_id : Int32
  entity_instance : Int32
  logical_entity : Bool
  sensor_type : Int32
  event_type : Int32
  name : String?
  raw_name : Bytes
  name_encoding : Int32
  analog_format : Int32
  unit_flags : Int32
  base_unit : Int32
  modifier_unit : Int32
  sharing_count : Int32
  conversion : SensorConversion?
}

///|
pub extend SdrSensor with Eq::{equal, not_equal}

///|
pub extend SdrSensor with @debug.Debug::{to_repr}

///|
fn signed_bits(value : Int32, width : Int32) -> Int32 {
  if (value & (1 << (width - 1))) != 0 {
    value - (1 << width)
  } else {
    value
  }
}

///|
pub fn SdrRecord::sensor(self : SdrRecord) -> SdrSensor? raise ProtocolError {
  guard self.record_type == 1 || self.record_type == 2 else { return None }
  let d = self.data
  let name_offset = if self.record_type == 1 { 42 } else { 26 }
  guard d.length() > name_offset else {
    raise invalid("truncated Full/Compact Sensor SDR")
  }
  let name_code = d[name_offset].to_int()
  let name_length = name_code & 31
  let name_end = name_offset + 1 + name_length
  guard name_length <= 16 && d.length() >= name_end else {
    raise invalid("invalid SDR sensor ID length")
  }
  if d.length() != name_end {
    // Sections 43.1/43.2 allow fixed-length SDRs. Only accept an
    // unambiguous single-byte name with a zero-filled 16-byte ID field.
    guard (name_code & 0xe0) == 0xc0 && name_length != 1 &&
      d.length() == name_offset + 17 &&
      slice(d, name_end, d.length()).to_array().all(value => value == 0) else {
      raise invalid("invalid SDR sensor ID length")
    }
  }
  let raw_name = slice(d, name_offset + 1, name_end)
  Some(self.sensor_with_name(name_code >> 6, raw_name))
}

///|
fn SdrRecord::sensor_with_name(
  self : SdrRecord,
  name_encoding : Int32,
  raw_name : Bytes,
) -> SdrSensor {
  let d = self.data
  // Printable ASCII is a safe subset of the 8-bit ASCII/Latin-1 encoding.
  let name = if name_encoding == 3 &&
    raw_name.to_array().all(b => b >= 0x20 && b <= 0x7e) {
    Some(
      String::from_array(
        raw_name.to_array().map(b => b.to_int().unsafe_to_char()),
      ),
    )
  } else {
    None
  }
  let conversion = if self.record_type == 1 {
    Some(SensorConversion::{
      linearization: d[18].to_int(),
      m: signed_bits(d[19].to_int() | ((d[20].to_int() & 0xc0) << 2), 10),
      b: signed_bits(d[21].to_int() | ((d[22].to_int() & 0xc0) << 2), 10),
      b_exponent: signed_bits(d[24].to_int() & 15, 4),
      result_exponent: signed_bits(d[24].to_int() >> 4, 4),
    })
  } else {
    None
  }
  {
    record_type: self.record_type,
    owner_id: d[0].to_int(),
    owner_lun: d[1].to_int() & 3,
    owner_channel: d[1].to_int() >> 4,
    number: d[2],
    entity_id: d[3].to_int(),
    entity_instance: d[4].to_int() & 0x7f,
    logical_entity: (d[4].to_int() & 0x80) != 0,
    sensor_type: d[7].to_int(),
    event_type: d[8].to_int(),
    name,
    raw_name,
    name_encoding,
    analog_format: d[15].to_int() >> 6,
    unit_flags: d[15].to_int() & 63,
    base_unit: d[16].to_int(),
    modifier_unit: d[17].to_int(),
    sharing_count: if self.record_type == 2 {
      d[18].to_int() & 15
    } else {
      0
    },
    conversion,
  }
}

///|
/// Check whether this single sensor can be read at BMC 0x20, channel/LUN 0.
/// Resolve a shared Compact record to one member before reading it.
pub fn SdrSensor::read_support(self : SdrSensor) -> String? {
  if self.owner_id != 0x20 || self.owner_lun != 0 || self.owner_channel != 0 {
    Some("unsupported sensor owner/channel/LUN; bridging is not implemented")
  } else if self.sharing_count > 1 {
    Some("shared Compact Sensor expansion is not implemented")
  } else {
    None
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum SensorValue {
  Numeric(Double)
  Discrete
  Unavailable
  ScanningDisabled
  Unsupported(String)
}

///|
pub extend SensorValue with Eq::{equal, not_equal}

///|
pub extend SensorValue with @debug.Debug::{to_repr}

///|
fn power10(exponent : Int32) -> Double {
  let mut result = 1.0
  for _ in 0..<exponent.abs() {
    result *= 10.0
  }
  if exponent < 0 {
    1.0 / result
  } else {
    result
  }
}

///|
fn convert_linear_raw(
  analog_format : Int32,
  conversion : SensorConversion,
  raw : Int32,
) -> Double {
  let value = match analog_format {
    0 => raw
    1 => if raw >= 128 { -(255 - raw) } else { raw }
    _ => signed_bits(raw, 8)
  }
  (
    conversion.m.to_double() * value.to_double() +
    conversion.b.to_double() * power10(conversion.b_exponent)
  ) *
  power10(conversion.result_exponent)
}

///|
/// Convert a raw setting using linear Full threshold factors. Reading availability
/// is a separate concern; Compact, discrete and nonlinear records return None.
pub fn SdrSensor::linear_value(self : SdrSensor, raw : Byte) -> Double? {
  if self.record_type != 1 || self.analog_format == 3 || self.event_type != 1 {
    return None
  }
  guard self.conversion is Some(conversion) else { return None }
  guard conversion.linearization == 0 else { return None }
  Some(convert_linear_raw(self.analog_format, conversion, raw.to_int()))
}

///|
fn convert_fixed_raw(
  analog_format : Int32,
  conversion : SensorConversion,
  raw : Int32,
) -> Double? {
  let x = convert_linear_raw(analog_format, conversion, raw)
  // IPMI v2.0 rev. 1.1, sections 36.3 and 43.1: apply L after the result scale.
  let value = match conversion.linearization {
    0 => x
    1 if x > 0.0 => @math.ln(x)
    2 if x > 0.0 => @math.log10(x)
    3 if x > 0.0 => @math.log2(x)
    4 => @math.exp(x)
    5 => @math.pow(10.0, x)
    6 => @math.pow(2.0, x)
    7 if x != 0.0 => 1.0 / x
    8 => x * x
    9 => x * x * x
    10 if x >= 0.0 => x.sqrt()
    11 => @math.cbrt(x)
    _ => return None
  }
  let exponential = conversion.linearization >= 4 && conversion.linearization <= 6
  // An exponential rounded to zero is outside the representable range too.
  if value.is_finite() && !(exponential && value == 0.0) {
    Some(value)
  } else {
    None
  }
}

///|
/// Convert a raw Full analog threshold value using a fixed SDR formula.
/// None means unsupported factors or a domain/range failure. No BMC query.
pub fn SdrSensor::engineering_value(self : SdrSensor, raw : Byte) -> Double? {
  if self.record_type != 1 || self.analog_format == 3 || self.event_type != 1 {
    return None
  }
  guard self.conversion is Some(conversion) else { return None }
  convert_fixed_raw(self.analog_format, conversion, raw.to_int())
}

///|
/// Convert readings with standard fixed Full SDR factors and a known domain.
/// Compact/discrete sensors never invent an analog value. Dynamic/OEM factors
/// remain unsupported, and unavailable readings are never replaced by zero.
pub fn SdrSensor::value(
  self : SdrSensor,
  reading : SensorReading,
) -> SensorValue {
  if !reading.reading_available {
    return Unavailable
  }
  if !reading.scanning_enabled {
    return ScanningDisabled
  }
  if self.sharing_count > 1 {
    return Unsupported("shared Compact Sensor expansion is not implemented")
  }
  if self.record_type == 2 || self.analog_format == 3 || self.event_type != 1 {
    return Discrete
  }
  guard self.conversion is Some(conversion) else {
    return Unsupported("missing conversion factors")
  }
  guard conversion.linearization >= 0 && conversion.linearization <= 11 else {
    return Unsupported("nonlinear/OEM sensor conversion is not implemented")
  }
  match convert_fixed_raw(self.analog_format, conversion, reading.raw_reading) {
    Some(value) => Numeric(value)
    None => Unsupported("fixed SDR conversion is undefined or out of range")
  }
}

///|
/// IPMI E7 §43.17 Table 43-15. Keep previously rendered symbols and do not
/// infer a unit for reserved entries. Unit codes are not a scale conversion.
fn sensor_unit(code : Int32) -> String? {
  match code {
    0 => Some("unspecified")
    1 => Some("degrees C")
    2 => Some("degrees F")
    3 => Some("degrees K")
    4 => Some("Volts")
    5 => Some("Amps")
    6 => Some("Watts")
    7 => Some("Joules")
    8 => Some("C")
    9 => Some("VA")
    10 => Some("cd/m²")
    11 => Some("lm")
    12 => Some("lx")
    13 => Some("cd")
    14 => Some("kPa")
    15 => Some("psi")
    16 => Some("N")
    17 => Some("CFM")
    18 => Some("RPM")
    19 => Some("Hz")
    20 => Some("microsecond")
    21 => Some("millisecond")
    22 => Some("second")
    23 => Some("minute")
    24 => Some("hour")
    25 => Some("day")
    26 => Some("week")
    27 => Some("mil")
    28 => Some("in")
    29 => Some("ft")
    30 => Some("in³")
    31 => Some("ft³")
    32 => Some("mm")
    33 => Some("cm")
    34 => Some("m")
    35 => Some("cm³")
    36 => Some("m³")
    37 => Some("L")
    38 => Some("fluid oz")
    39 => Some("rad")
    40 => Some("sr")
    41 => Some("revolutions")
    42 => Some("cycles")
    43 => Some("g-force")
    44 => Some("oz")
    45 => Some("lb")
    46 => Some("ft·lbf")
    47 => Some("oz·in")
    48 => Some("G")
    49 => Some("gilbert")
    50 => Some("H")
    51 => Some("mH")
    52 => Some("F")
    53 => Some("µF")
    54 => Some("Ω")
    55 => Some("S")
    56 => Some("mol")
    57 => Some("Bq")
    58 => Some("ppm")
    60 => Some("dB")
    61 => Some("dB(A)")
    62 => Some("dB(C)")
    63 => Some("Gy")
    64 => Some("Sv")
    65 => Some("color temperature K")
    66 => Some("bit")
    67 => Some("kbit")
    68 => Some("Mbit")
    69 => Some("Gbit")
    70 => Some("byte")
    71 => Some("kB")
    72 => Some("MB")
    73 => Some("GB")
    74 => Some("data words")
    75 => Some("double words")
    76 => Some("quad words")
    77 => Some("memory lines")
    78 => Some("hits")
    79 => Some("misses")
    80 => Some("retries")
    81 => Some("resets")
    82 => Some("overruns/overflows")
    83 => Some("underruns")
    84 => Some("collisions")
    85 => Some("packets")
    86 => Some("messages")
    87 => Some("characters")
    88 => Some("errors")
    89 => Some("correctable errors")
    90 => Some("uncorrectable errors")
    91 => Some("fatal errors")
    92 => Some("grams")
    _ => None
  }
}

///|
/// Common IPMI unit names with percentage, modifier and rate. Unknown/reserved
/// unit codes return None, with original unit fields retained on the sensor.
pub fn SdrSensor::unit(self : SdrSensor) -> String? {
  let relation = (self.unit_flags >> 1) & 3
  let rate = self.unit_flags >> 3
  guard relation != 3 && rate != 7 else { return None }
  guard sensor_unit(self.base_unit) is Some(base) else { return None }
  let percent = (self.unit_flags & 1) != 0
  let mut label = if percent && self.base_unit == 0 && relation == 0 {
    "percent"
  } else {
    (if percent { "% " } else { "" }) + base
  }
  if relation != 0 {
    guard sensor_unit(self.modifier_unit) is Some(modifier) else { return None }
    label += (if relation == 1 { "/" } else { "*" }) + modifier
  }
  if rate != 0 {
    let rates = ["", "/us", "/ms", "/s", "/min", "/hour", "/day"]
    label += rates[rate]
  }
  Some(label)
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum SensorState {
  Unavailable
  ScanningDisabled
  MissingStatus
  Threshold(Int32)
  Discrete(Int32)
}

///|
pub extend SensorState with Eq::{equal, not_equal}

///|
pub extend SensorState with @debug.Debug::{to_repr}

///|
/// Threshold bits 0..5 are LNC/LCR/LNR/UNC/UCR/UNR. Discrete bits 0..14
/// remain an event-type-specific mask, not a generic healthy/fault boolean.
/// A missing optional high discrete byte defaults to zero.
pub fn SdrSensor::state(
  self : SdrSensor,
  reading : SensorReading,
) -> SensorState {
  if !reading.reading_available {
    return Unavailable
  }
  if !reading.scanning_enabled {
    return ScanningDisabled
  }
  let d = reading.status_bits
  if self.event_type == 1 {
    if d.length() < 1 {
      MissingStatus
    } else {
      Threshold(d[0].to_int() & 63)
    }
  } else if d.length() == 0 {
    MissingStatus
  } else {
    let high = if d.length() == 1 { 0 } else { d[1].to_int() << 8 }
    Discrete((d[0].to_int() | high) & 0x7fff)
  }
}

///|
/// ipmitool-style threshold severity, preserving the full mask in Threshold.
/// Unavailable/missing/discrete states return None, never "ok".
pub fn SensorState::threshold_status(self : SensorState) -> String? {
  guard self is Threshold(mask) else { return None }
  Some(
    if (mask & 0x24) != 0 {
      "nr"
    } else if (mask & 0x12) != 0 {
      "cr"
    } else if (mask & 0x09) != 0 {
      "nc"
    } else {
      "ok"
    },
  )
}

///|
/// Common discrete event names; None means an unknown bit or event/sensor type.
/// The input is an asserted bit offset (0..14), not a raw sensor reading.
pub fn SdrSensor::discrete_state_name(
  self : SdrSensor,
  offset : Int32,
) -> String? {
  let non_analog = self.record_type == 2 || self.analog_format == 3
  if self.event_type == 0x01 && non_analog {
    threshold_event_description(offset)
  } else if self.event_type >= 2 && self.event_type <= 0x0c {
    generic_discrete_description(self.event_type, offset)
  } else if self.event_type != 0x6f {
    None
  } else if self.sensor_type == 0x08 {
    // Keep the sampled SDR names used by the compatibility formatter.
    let names = [
      "Presence detected", "Failure detected", "Predictive failure", "Power Supply AC lost",
      "AC lost or out-of-range", "AC out-of-range, but present", "Config Error",
      "Power Supply Inactive",
    ]
    names.get(offset)
  } else if !non_analog &&
    (
      self.sensor_type == 0x07 ||
      self.sensor_type == 0x0d ||
      self.sensor_type == 0x25
    ) {
    // These sampled families require a Compact or explicitly non-analog Full SDR.
    None
  } else {
    sensor_specific_description(self.sensor_type, offset)
  }
}
