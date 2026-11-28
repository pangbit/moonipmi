///|
fn identify_interval(text : String) -> Byte raise CliError {
  let value = number(text, 0, 255) catch {
    CliError("numeric argument out of supported range") =>
      raise CliError("Given interval is too big.")
    _ => raise CliError("Invalid interval given.")
  }
  value.to_byte()
}

///|
async fn run_identify(client : @ipmi.Client, argument : String) -> Int32 {
  if argument == "help" {
    @io.Writer::write(@stdio.stderr,
      "chassis identify <interval>\n                 default is 15 seconds\n                 0 to turn off\n                 force to turn on indefinitely\n",
    )
    return 1
  }
  let force = argument == "force"
  let request = if argument.is_empty() {
    @ipmi.IdentifyRequest::Default
  } else if force {
    Force
  } else {
    let interval = identify_interval(argument) catch {
      CliError(message) => {
        @io.Writer::write(@stdio.stderr, "\{message}\n")
        close_power_client(client)
        return 1
      }
    }
    Interval(interval)
  }
  let result = Ok(client.identify(request)) catch { error => Err(error) }
  let exit_code = match result {
    Ok(response) =>
      if response.completion_code != 0 {
        @io.Writer::write(@stdio.stderr,
          "Set Chassis Identify failed: \{completion_text(response.completion_code)}\n",
        )
        if force {
          @io.Writer::write(@stdio.stderr, "Chassis may not support Force Identify On\n\n")
        }
        1
      } else {
        let text = if argument.is_empty() {
          "default (15 seconds)"
        } else if force {
          "indefinite"
        } else {
          match request {
            Interval(value) =>
              if value == 0 {
                "off"
              } else {
                "\{value.to_int()} seconds"
              }
            _ => ""
          }
        }
        @io.Writer::write(@stdio.stdout, "Chassis identify interval: \{text}\n")
        0
      }
    Err(_) => {
      @io.Writer::write(@stdio.stderr, "Unable to set Chassis Identify\n")
      1
    }
  }
  close_power_client(client)
  exit_code
}
