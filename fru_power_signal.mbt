///|
/// A predictive-failure signaling mode declared in a saved PSU record.
/// None of the modes indicates that a failure actually occurred.
#derive(Eq, @debug.Debug)
pub(all) enum FruPowerSignalMode {
  PowerSignalNotAdvertised
  PowerSignalDigital(fails_when_asserted~ : Bool)
  PowerSignalTachometer(pulses_per_rotation~ : Int32, lower_threshold_rps~ : Int32)
}

///|
pub extend FruPowerSignalMode with Eq::{equal, not_equal}

///|
pub extend FruPowerSignalMode with @debug.Debug::{to_repr}

///|
/// The stored capability flags and predictive-failure threshold byte.
#derive(Eq, @debug.Debug)
pub struct FruPowerSignal {
  flags_raw : Byte
  threshold_raw : Byte
}

///|
pub extend FruPowerSignal with Eq::{equal, not_equal}

///|
pub extend FruPowerSignal with @debug.Debug::{to_repr}

///|
pub fn FruPowerSignal::mode(self : FruPowerSignal) -> FruPowerSignalMode {
  if (self.flags_raw & 1) == 0 {
    PowerSignalNotAdvertised
  } else if self.threshold_raw == 0 {
    PowerSignalDigital(fails_when_asserted=(self.flags_raw & 0x10) == 0)
  } else {
    PowerSignalTachometer(
      pulses_per_rotation=if (self.flags_raw & 0x10) == 0 { 1 } else { 2 },
      lower_threshold_rps=self.threshold_raw.to_int(),
    )
  }
}

///|
pub fn FruPowerSignal::autoswitch_advertised(self : FruPowerSignal) -> Bool {
  (self.flags_raw & 4) != 0
}

///|
pub fn FruPowerSignal::power_factor_correction_advertised(self : FruPowerSignal) -> Bool {
  (self.flags_raw & 2) != 0
}

///|
/// Decode declarations in image order, without interpreting current signals
/// or determining electrical compatibility (FRU §18.1.12 and §18.1.15).
pub fn FruInventory::power_signals(self : FruInventory) -> Array[FruPowerSignal] raise ProtocolError {
  let result : Array[FruPowerSignal] = []
  guard self.multirecord is Some(data) else { return result }
  fru_multirecord(data, 0, data.length(), fn(kind, start, end) raise ProtocolError {
    if kind == 0 {
      guard end - start == 24 else {
        raise invalid("invalid FRU Power Supply Information record length")
      }
      result.push({ flags_raw: data[start + 17], threshold_raw: data[start + 23] })
    }
  })
  result
}
