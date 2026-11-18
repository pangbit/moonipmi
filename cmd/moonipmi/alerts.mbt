///|
// ipmitool 1.8.19 ipmi_lan_alert_print: labels are padded to 24 ASCII columns.
fn alert_text(alert : @ipmi.LanAlertDestination) -> String {
  let kind = alert.destination_type
  let output = StringBuilder()
  output.write_string("Alert Destination       : \{kind.destination}\n")
  output.write_string(
    "Alert Acknowledge       : \{if kind.acknowledged { "Acknowledged" } else { "Unacknowledged" }}\n",
  )
  output.write_string("Destination Type        : \{kind.kind_description()}\n")
  let interval = if kind.acknowledged {
    "Acknowledge Timeout"
  } else {
    "Retry Interval"
  }
  output.write_string("\{interval.pad_end(24, ' ')}: \{kind.timeout_seconds}\n")
  output.write_string("Number of Retries       : \{kind.retries}\n")
  if alert.address.ipv4 is Some(address) {
    output.write_string(
      "Alert Gateway           : \{if address.backup_gateway { "Backup" } else { "Default" }}\n",
    )
    let ip = [
      for byte in address.address => byte.to_int().to_string()
    ].join(".")
    let mac = [ for byte in address.mac_address => byte.to_hex() ].join(":")
    output.write_string("Alert IP Address        : \{ip}\n")
    output.write_string("Alert MAC Address       : \{mac}\n")
  }
  output.write_string("\n")
  output.to_string()
}

///|
// Reference print-all ignores each entry's failure and continues with exit 0.
// Retain the CLI's own diagnostic text and acquisition-before-output contract.
fn alerts_text(alerts : @ipmi.LanAlerts) -> (String, String) {
  let output = StringBuilder()
  let errors = StringBuilder()
  for entry in alerts.destinations {
    output.write_string(alert_text(entry.configuration())) catch {
      @ipmi.ProtocolError(message) =>
        errors.write_string("moonipmi: \{message}\n")
    }
  }
  (output.to_string(), errors.to_string())
}
