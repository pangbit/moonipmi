///|
/// The stored signed endpoints, in millivolts. Do not reorder or use as
/// evidence of measured input.
#derive(Eq, @debug.Debug)
pub struct FruInputVoltageRange {
  low_mv : Int32
  high_mv : Int32
}

///|
pub extend FruInputVoltageRange with Eq::{equal, not_equal}

///|
pub extend FruInputVoltageRange with @debug.Debug::{to_repr}

///|
/// Ratings from the stored Power Supply Information record (FRU §18.1).
/// A missing frequency pair means both bytes were zero, denoting DC only.
#derive(Eq, @debug.Debug)
pub struct FruPowerInput {
  range1 : FruInputVoltageRange
  range2 : FruInputVoltageRange?
  frequency_hz : (Int32, Int32)?
  inrush_amps : Int32?
  inrush_ms : Int32?
  dropout_ms : Int32
}

///|
pub extend FruPowerInput with Eq::{equal, not_equal}

///|
pub extend FruPowerInput with @debug.Debug::{to_repr}

///|
fn fru_input_range(data : Bytes, offset : Int32) -> FruInputVoltageRange {
  {
    low_mv: signed_bits(u16(data, offset), 16) * 10,
    high_mv: signed_bits(u16(data, offset + 2), 16) * 10,
  }
}

///|
pub fn FruInventory::power_input_specs(
  self : FruInventory,
) -> Array[FruPowerInput] raise ProtocolError {
  let result : Array[FruPowerInput] = []
  guard self.multirecord is Some(data) else { return result }
  fru_multirecord(data, 0, data.length(), fn(kind, start, end) raise ProtocolError {
    if kind == 0 {
      guard end - start == 24 else {
        raise invalid("invalid FRU Power Supply Information record length")
      }
      let second = fru_input_range(data, start + 10)
      let frequency_low = data[start + 14].to_int()
      let frequency_high = data[start + 15].to_int()
      let inrush = data[start + 4].to_int()
      result.push({
        range1: fru_input_range(data, start + 6),
        range2: if second.low_mv == 0 && second.high_mv == 0 { None } else { Some(second) },
        frequency_hz: if frequency_low == 0 && frequency_high == 0 {
          None
        } else {
          Some((frequency_low, frequency_high))
        },
        inrush_amps: if inrush == 0xff { None } else { Some(inrush) },
        inrush_ms: if inrush == 0xff { None } else { Some(data[start + 5].to_int()) },
        dropout_ms: data[start + 16].to_int(),
      })
    }
  })
  result
}
