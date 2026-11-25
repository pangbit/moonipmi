///|
#derive(Eq, @debug.Debug)
pub(all) enum SavedKcsPhase {
  Idle
  ReadPhase
  WritePhase
  ErrorPhase
}

///|
pub extend SavedKcsPhase with Eq::{equal, not_equal}

///|
pub extend SavedKcsPhase with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct SavedKcsStatus {
  raw : Byte
  phase : SavedKcsPhase
  last_reported_command_register : Bool
  sms_attention : Bool
  input_buffer_full : Bool
  output_buffer_full : Bool
}

///|
pub extend SavedKcsStatus with Eq::{equal, not_equal}

///|
pub extend SavedKcsStatus with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct SavedSmicFlags {
  raw : Byte
  receive_data_ready : Bool
  transmit_data_ready : Bool
  smi : Bool
  event_attention : Bool
  sms_attention : Bool
  busy : Bool
}

///|
pub extend SavedSmicFlags with Eq::{equal, not_equal}

///|
pub extend SavedSmicFlags with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct SavedBtControlReadback {
  raw : Byte
  bmc_busy : Bool
  host_busy : Bool
  sms_attention : Bool
  bmc_to_host_attention : Bool
  host_to_bmc_attention : Bool
  unexpected_readback_bits : Byte
}

///|
pub extend SavedBtControlReadback with Eq::{equal, not_equal}

///|
pub extend SavedBtControlReadback with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub(all) enum SavedHostInterfaceStatus {
  KcsStatus(SavedKcsStatus)
  SmicFlags(SavedSmicFlags)
  BtControl(SavedBtControlReadback)
}

///|
pub extend SavedHostInterfaceStatus with Eq::{equal, not_equal}

///|
pub extend SavedHostInterfaceStatus with @debug.Debug::{to_repr}

///|
/// One saved register readback byte from the caller-selected KCS, SMIC or
/// BT layout (IPMI Tables 9-1/2, 10-1 and 11-2). A flag says only what
/// the file reports. No equipment, current state or action is inferred.
pub fn decode_saved_host_interface_status(
  kind : HostInterfaceKind,
  data : Bytes,
) -> SavedHostInterfaceStatus raise ProtocolError {
  guard data.length() == 1 else { raise invalid("saved host interface status must contain one byte") }
  let raw = data[0]
  let flagged = bit => (raw & bit) != 0
  match kind {
    Kcs => KcsStatus({
      raw,
      phase: match raw >> 6 {
        0 => Idle
        1 => ReadPhase
        2 => WritePhase
        _ => ErrorPhase
      },
      last_reported_command_register: flagged(0x08),
      sms_attention: flagged(0x04),
      input_buffer_full: flagged(0x02),
      output_buffer_full: flagged(0x01),
    })
    Smic => SmicFlags({
      raw,
      receive_data_ready: flagged(0x80),
      transmit_data_ready: flagged(0x40),
      smi: flagged(0x10),
      event_attention: flagged(0x08),
      sms_attention: flagged(0x04),
      busy: flagged(0x01),
    })
    Bt => BtControl({
      raw,
      bmc_busy: flagged(0x80),
      host_busy: flagged(0x40),
      sms_attention: flagged(0x10),
      bmc_to_host_attention: flagged(0x08),
      host_to_bmc_attention: flagged(0x04),
      // These two bits should read as zero, not as a recorded operation.
      unexpected_readback_bits: raw & 3,
    })
    Ssif => raise invalid("SSIF has no supported host status byte layout")
  }
}
