///|
fn sel_event_receiver_text(value : @ipmi.ReportedEventReceiver) -> String {
  let interpretation = match value.setting() {
    GenerationDisabled => "Event message generation reported disabled\n"
    ReceiverUnrecognized =>
      "Receiver encoding unrecognized; no address inferred\n"
    ReceiverDeclared(address, lun) =>
      "Declared 7-bit IPMB address: 0x\{address.to_hex()}; LUN: \{lun.to_int()}\n"
  }
  "Event receiver setting (reported, not verified)\n" +
  "  Raw address and LUN: 0x\{value.address_raw.to_hex()} 0x\{value.lun_raw.to_hex()}\n" +
  "  " +
  interpretation
}
