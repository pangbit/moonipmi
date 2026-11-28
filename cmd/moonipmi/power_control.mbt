///|
let power_control_usage : String =
  #|chassis power Commands: status, on, off, cycle, reset, diag, soft
  #|

///|
fn power_action(action : String) -> (@ipmi.PowerControlAction, String)? {
  match action {
    "on" | "up" => Some((PowerUp, "Up/On"))
    "off" | "down" => Some((PowerDown, "Down/Off"))
    "cycle" => Some((PowerCycle, "Cycle"))
    "reset" => Some((HardReset, "Reset"))
    "diag" => Some((PulseDiag, "Diag"))
    "soft" | "acpi" => Some((AcpiSoft, "Soft"))
    _ => None
  }
}

///|
async fn close_power_client(client : @ipmi.Client) -> Unit {
  let response = client.close_response() catch {
    @ipmi.ProtocolError("session is closed") => return
    _ => {
      @io.Writer::write(@stdio.stderr, "Close Session command failed\n")
      return
    }
  }
  if response.completion_code != 0 {
    @io.Writer::write(@stdio.stderr,
      "Close Session command failed: \{completion_text(response.completion_code)}\n",
    )
  }
}

///|
async fn run_power_control(client : @ipmi.Client, action : String) -> Int32 {
  if action == "help" {
    @io.Writer::write(@stdio.stderr, power_control_usage)
    return 0
  }
  guard power_action(action) is Some((command, label)) else {
    @io.Writer::write(@stdio.stderr, "Invalid chassis power command: \{action}\n")
    return 1
  }
  let result = Ok(client.power_control(command)) catch { error => Err(error) }
  let exit_code = match result {
    Ok(response) =>
      if response.completion_code == 0 {
        @io.Writer::write(@stdio.stdout, "Chassis Power Control: \{label}\n")
        0
      } else {
        @io.Writer::write(@stdio.stderr,
          "Set Chassis Power Control to \{label} failed: \{completion_text(response.completion_code)}\n",
        )
        1
      }
    Err(_) => {
      @io.Writer::write(@stdio.stderr, "Unable to set Chassis Power Control to \{label}\n")
      1
    }
  }
  close_power_client(client)
  exit_code
}
