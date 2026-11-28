///|
async fn run_saved_host_interface_status(
  kind : @ipmi.HostInterfaceKind,
  path : String,
) -> Unit {
  let status = @ipmi.decode_saved_host_interface_status(
    kind,
    read_local_capture(path, 1L, "saved host interface status"),
  )
  let flag = fn(value) { if value { "set" } else { "clear" } }
  let lines = match status {
    KcsStatus(status) => {
      let phase = match status.phase {
        Idle => "idle"
        ReadPhase => "read"
        WritePhase => "write"
        ErrorPhase => "error"
      }
      let last_class = if status.last_reported_command_register {
        "command register"
      } else {
        "input-data register"
      }
      [
        "Saved KCS status byte (not current interface state)",
        "  Status (raw): 0x\{status.raw.to_hex()}",
        "  Reported phase: \{phase}",
        "  Last register class: \{last_class}",
        "  SMS attention: \{flag(status.sms_attention)}",
        "  Input buffer full: \{flag(status.input_buffer_full)}",
        "  Output buffer full: \{flag(status.output_buffer_full)}",
      ]
    }
    SmicFlags(status) =>
      [
        "Saved SMIC flags byte (not current interface state)",
        "  Flags (raw): 0x\{status.raw.to_hex()}",
        "  Receive data ready: \{flag(status.receive_data_ready)}",
        "  Transmit data ready: \{flag(status.transmit_data_ready)}",
        "  SMI indicated: \{flag(status.smi)}",
        "  Event attention: \{flag(status.event_attention)}",
        "  SMS attention: \{flag(status.sms_attention)}",
        "  Busy: \{flag(status.busy)}",
      ]
    BtControl(status) =>
      [
        "Saved BT control readback (not current interface state)",
        "  Control (raw): 0x\{status.raw.to_hex()}",
        "  BMC busy: \{flag(status.bmc_busy)}",
        "  Host busy: \{flag(status.host_busy)}",
        "  SMS attention: \{flag(status.sms_attention)}",
        "  BMC-to-host attention: \{flag(status.bmc_to_host_attention)}",
        "  Host-to-BMC attention: \{flag(status.host_to_bmc_attention)}",
        "  Unexpected readback bits: 0x\{status.unexpected_readback_bits.to_hex()}",
      ]
  }
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
