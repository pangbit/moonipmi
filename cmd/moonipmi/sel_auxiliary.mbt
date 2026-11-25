///|
fn sel_auxiliary_log_name(log : @ipmi.SelAuxiliaryLog) -> String {
  match log {
    MachineCheckLog => "MCA"
    OemLogOne => "OEM 1"
    OemLogTwo => "OEM 2"
  }
}

///|
fn sel_auxiliary_status_text(status : @ipmi.SelAuxiliaryStatus) -> String {
  let log = sel_auxiliary_log_name(status.log)
  let stamp = ipmi_timestamp_class(status.last_addition)
  let detail = match status.detail {
    MachineCheckCount(count) => {
      let display = count
        .map(value => value.to_string())
        .unwrap_or("unspecified")
      "  Entries       : \{display}\n"
    }
    OemAuxiliaryStatus(enterprise, bytes) => {
      let vendor = sensor_hex(enterprise.reinterpret_as_int(), 6)
      let raw = [ for value in bytes => value.to_hex() ].join("")
      "  Enterprise ID : 0x\{vendor}\n  OEM Status    : \{raw}\n"
    }
  }
  "Auxiliary log \{log} (metadata only)\n" +
  "  Last Addition : \{status.last_addition} (\{stamp})\n" +
  detail
}
