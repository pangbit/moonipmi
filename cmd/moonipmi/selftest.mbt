///|
// Get Self Test Results only reads stored status. The reference MC and chassis
// commands give the same two bytes different text and process exit semantics.
fn selftest_text(
  result : @ipmi.SelfTestResult,
  chassis~ : Bool,
) -> (String, Int32) {
  let code = result.code.to_byte().to_hex()
  let detail = result.detail.to_byte().to_hex()
  let output = StringBuilder()
  if chassis {
    output.write_string("Self Test Results    : ")
    match result.status() {
      Passed => output.write_string("passed\n")
      NotImplemented => output.write_string("not implemented\n")
      Corrupted => {
        output.write_string("device error\n")
        for
          bit, label in [
            "firmware corrupted", "boot block corrupted", "FRU Internal Use Area corrupted",
            "SDR Repository empty", "IPMB not responding", "cannot access BMC FRU",
            "cannot access SDR Repository", "cannot access SEL Device",
          ] {
          if (result.detail & (1 << bit)) != 0 {
            output.write_string("                       [\{label}]\n")
          }
        }
      }
      FatalError => output.write_string("Fatal hardware error: \{detail}h\n")
      Reserved | DeviceSpecific =>
        output.write_string("Device-specific failure \{code}h:\{detail}h\n")
    }
    return (output.to_string(), 0)
  }
  let exit_code = match result.status() {
    Passed => {
      output.write_string("Selftest: passed\n")
      0
    }
    NotImplemented => {
      output.write_string("Selftest: not implemented\n")
      1
    }
    Corrupted => {
      output.write_string("Selftest: device corrupted\n")
      for
        bit, label in [
          " -> SEL device not accessible", " -> SDR repository not accessible", "FRU device not accessible",
          "IPMB signal lines do not respond", "SDR repository empty", "Internal Use Area corrupted",
          "Controller update boot block corrupted", "controller operational firmware corrupted",
        ] {
        if (result.detail & (1 << (7 - bit))) != 0 {
          output.write_string("\{label}\n")
        }
      }
      1
    }
    FatalError => {
      output.write_string(
        "Selftest     : fatal error\nFailure code : \{detail}\n",
      )
      1
    }
    Reserved => {
      output.write_string("Selftest: N/A") // The reference omits the newline.
      1
    }
    DeviceSpecific => {
      output.write_string(
        "Selftest     : device specific (\{code.to_upper()}h)\nFailure code : \{detail.to_upper()}h\n",
      )
      0
    }
  }
  (output.to_string(), exit_code)
}
