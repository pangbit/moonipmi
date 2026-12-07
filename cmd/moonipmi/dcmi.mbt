///|
fn dcmi_bit_names(
  output : StringBuilder,
  data : Int32,
  names : Array[String],
) -> Unit {
  for index in 0..<names.length() {
    if (data & (1 << index)) != 0 {
      output.write_string("        " + names[index] + "\n")
    }
  }
}

///|
fn dcmi_discover_text(capabilities : @ipmi.DcmiCapabilities) -> String {
  let output = StringBuilder()
  let raw = capabilities.raw
  let selector = capabilities.selector
  let data1 = raw[4].to_int()
  let data2 = raw[5].to_int()
  let data3 = raw[6].to_int()
  let data4 = raw[7].to_int()
  match selector {
    1 => {
      output.write_string("    Supported DCMI capabilities:\n")
      output.write_string("\n         Mandatory platform capabilities\n")
      dcmi_bit_names(output, data1, [
        "Identification support available", "SEL logging available", "Chassis power available",
        "Temperature monitor available",
      ])
      output.write_string("\n         Optional platform capabilities\n")
      dcmi_bit_names(output, data2, ["Power management available"])
      output.write_string("\n         Managebility access capabilities\n")
      dcmi_bit_names(output, data3, [
        "In-band KCS channel available", "Out-of-band serial TMODE available", "Out-of-band secondary LAN channel available",
        "Out-of-band primary LAN channel available", "SOL enabled", "VLAN capable",
      ])
    }
    2 => {
      output.write_string("\n    Mandatory platform attributes:\n")
      output.write_string("\n         SEL Attributes: ")
      output.write_string(
        "\n               SEL automatic rollover is " +
        (if (data2 & 128) != 0 { "enabled" } else { "not present" }),
      )
      output.write_string(
        "\n               \{(data1 | (data2 << 8)) & 0xfff} SEL entries\n",
      )
      output.write_string("\n         Identification Attributes: \n")
      dcmi_bit_names(output, data3, ["GUID", "DHCP hostname", "Asset tag"])
      output.write_string("\n         Temperature Monitoring Attributes: \n")
      dcmi_bit_names(output, data4, ["inlet", "cpu", "baseboard"])
    }
    3 => {
      output.write_string("\n    Optional Platform Attributes: \n")
      output.write_string("\n         Power Management:\n")
      if data1 == 0x40 {
        output.write_string(
          "                Slave address of device: 20h (BMC)\n",
        )
      } else {
        output.write_string(
          "                Slave address of device: \{data1.to_string(radix=16)}h (8bits)(Satellite/External controller)\n",
        )
      }
      let channel = data2 >> 4
      if channel == 0 {
        output.write_string(
          "                Channel number is 0h (Primary BMC)\n",
        )
      } else {
        output.write_string(
          "                Channel number is \{channel.to_string(radix=16)}h \n",
        )
      }
      output.write_string(
        "                    Device revision is \{data2 & 15} \n",
      )
    }
    _ => {
      output.write_string("\n    Manageability Access Attributes: \n")
      if data1 == 0xff {
        output.write_string(
          "         Primary LAN channel is not available for OOB\n",
        )
      } else {
        output.write_string(
          "         Primary LAN channel number: \{data1} is available\n",
        )
      }
      if data2 == 0xff {
        output.write_string(
          "         Secondary LAN channel is not available for OOB\n",
        )
      } else {
        output.write_string(
          "         Secondary LAN channel number: \{data2} is available\n",
        )
      }
      if data3 == 0xff {
        output.write_string("         No serial channel is available\n")
      } else {
        output.write_string(
          "         Serial channel number: \{data3} is available\n",
        )
      }
    }
  }
  output.to_string()
}

///|
async fn run_dcmi_discover(client : @ipmi.Client) -> Unit {
  let output = StringBuilder()
  for selector in 1..<5 {
    output.write_string(dcmi_discover_text(client.dcmi_capabilities(selector)))
  }
  @io.Writer::write(@stdio.stdout, output.to_string() + "\n")
}

///|
async fn run_dcmi_asset_tag(client : @ipmi.Client) -> Unit {
  let tag = client.dcmi_asset_tag()
  let output = if tag.completion_code == 0 &&
    tag.raw.iter().all(byte => byte >= 0x20 && byte <= 0x7e) {
    "\n Asset tag: \{@utf8.decode(tag.raw)}\n\n"
  } else {
    let code = tag.completion_code.to_byte().to_hex()
    let hex = [ for byte in tag.raw => byte.to_hex() ].join("")
    "\n Asset tag (raw hex, completion 0x\{code}): \{hex}\n"
  }
  @io.Writer::write(@stdio.stdout, output)
}

///|
async fn run_dcmi_controller_id(client : @ipmi.Client) -> Unit {
  let raw = client.dcmi_controller_id()
  let label = "Get Management Controller Identifier String"
  let output = if raw.iter().all(byte => byte >= 0x20 && byte <= 0x7e) {
    "\n \{label}: \{@utf8.decode(raw)}\n\n"
  } else {
    let hex = [ for byte in raw => byte.to_hex() ].join("")
    "\n \{label} (raw hex): \{hex}\n"
  }
  @io.Writer::write(@stdio.stdout, output)
}

///|
fn dcmi_power_reading_text(reading : @ipmi.DcmiPowerReading) -> Bytes raise {
  guard reading.measurement_active() else {
    return b"\n    Power reading state is:                   deactivated\n\n\n"
  }
  let current = reading.current_watts.to_string().pad_start(8, ' ')
  let minimum = reading.minimum_watts.to_string().pad_start(8, ' ')
  let maximum = reading.maximum_watts.to_string().pad_start(8, ' ')
  let average = reading.average_watts.to_string().pad_start(8, ' ')
  let seconds = (reading.sampling_period_ms / 1000U)
    .to_string()
    .pad_start(8, '0')
  @utf8.encode(
    "\n    Instantaneous power reading:              \{current} Watts\n" +
    "    Minimum during sampling period:           \{minimum} Watts\n" +
    "    Maximum during sampling period:           \{maximum} Watts\n" +
    "    Average power reading over sample period: \{average} Watts\n" +
    "    IPMI timestamp:                           ",
  ) +
  boot_timestamp(reading.timestamp_raw, context="DCMI power") +
  @utf8.encode(
    "    Sampling period:                          \{seconds} Seconds.\n" +
    "    Power reading state is:                   activated\n\n\n",
  )
}

///|
async fn run_dcmi_power_reading(client : @ipmi.Client) -> Unit {
  @io.Writer::write(
    @stdio.stdout,
    dcmi_power_reading_text(client.dcmi_power_reading()),
  )
}

///|
fn dcmi_power_limit_text(limit : @ipmi.DcmiPowerLimit) -> String {
  let (state, settings) = match limit {
    Active(settings) => ("Power Limit Active", Some(settings))
    Inactive(settings) => ("No Active Power Limit", settings)
  }
  let header = "\n    Current Limit State: \{state}\n"
  guard settings is Some(value) else {
    return header + "    Limit settings:       unavailable\n\n\n"
  }
  let action = match value.exception_action {
    0 => "No Action"
    1 => "Hard Power Off & Log Event to SEL"
    0x11 => "Log Event to SEL"
    code if code >= 0x02 && code <= 0x10 => "OEM reserved (\{code.to_hex()}h)"
    code => "Unknown (0x\{code.to_hex()})"
  }
  header +
  "    Exception actions:   \{action}\n" +
  "    Power Limit:         \{value.limit_watts} Watts\n" +
  "    Correction time:     \{value.correction_time_ms} milliseconds\n" +
  "    Sampling period:     \{value.sampling_period_seconds} seconds\n\n\n"
}

///|
async fn run_dcmi_power_limit(client : @ipmi.Client) -> Unit {
  @io.Writer::write(
    @stdio.stdout,
    dcmi_power_limit_text(client.dcmi_power_limit()),
  )
}

///|
fn dcmi_temperature_text(
  readings : Array[@ipmi.DcmiTemperatureReading],
) -> String {
  let output = StringBuilder()
  output.write_string("\n\tEntity ID\t\t\tEntity Instance\t   Temp. Readings")
  for reading in readings {
    let description = match reading.entity {
      0x40 => "Inlet air temperature(40h)"
      0x41 => "CPU temperature sensors(41h)"
      _ => "Baseboard temperature sensors(42h)"
    }
    output.write_string(
      "\n" +
      description +
      "\t\t" +
      reading.instance.to_string() +
      "\t\t" +
      (if reading.negative { "-" } else { "+" }) +
      "\{reading.magnitude} C",
    )
  }
  output.to_string()
}

///|
fn dcmi_completion_text(code : Int32) -> String {
  match code {
    0x80 => "Parameter not supported"
    0x81 => "Something else has already claimed these parameters"
    0x82 => "Not supported or failed to write a read-only parameter"
    0x83 => "Access mode is not supported"
    0x84 => "Power/Thermal limit out of range"
    0x85 => "Correction/Exception time out of range"
    0x89 => "Sample/Statistics Reporting period out of range"
    0x8a => "Power limit already active"
    _ => completion_text(code)
  }
}

///|
async fn run_dcmi_get_temp_reading(client : @ipmi.Client) -> Unit {
  let report = client.dcmi_temperature_report()
  @io.Writer::write(@stdio.stdout, dcmi_temperature_text(report.readings) + "\n")
  for skipped in report.skipped_entities {
    @io.Writer::write(@stdio.stderr,
      "\n    DCMI request failed because: \{dcmi_completion_text(skipped.completion_code)} (\{skipped.completion_code.to_string(radix=16)})\n",
    )
  }
}
