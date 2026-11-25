///|
/// Stored voltage fields from FRU §18.2/18.3. The two fields after nominal
/// are shown as recorded, not combined with nominal as effective limits.
#derive(Eq, @debug.Debug)
pub struct FruRailVoltageSpec {
  kind : FruPowerRailKind
  number : Int32?
  nominal_mv : Int32
  first_field_mv : Int32
  second_field_mv : Int32
}

///|
pub extend FruRailVoltageSpec with Eq::{equal, not_equal}

///|
pub extend FruRailVoltageSpec with @debug.Debug::{to_repr}

///|
pub fn FruInventory::rail_voltage_specs(
  self : FruInventory,
) -> Array[FruRailVoltageSpec] raise ProtocolError {
  let result : Array[FruRailVoltageSpec] = []
  guard self.multirecord is Some(data) else { return result }
  fru_multirecord(data, 0, data.length(), fn(code, at, end) raise ProtocolError {
    guard fru_power_rail_kind(code) is Some(kind) else { return }
    guard end - at == 13 else {
      raise invalid("invalid FRU DC rail record length")
    }
    let number = data[at].to_int() & 15
    result.push({
      kind,
      number: if number == 0 { None } else { Some(number) },
      nominal_mv: signed_bits(u16(data, at + 1), 16) * 10,
      first_field_mv: signed_bits(u16(data, at + 3), 16) * 10,
      second_field_mv: signed_bits(u16(data, at + 5), 16) * 10,
    })
  })
  result
}
