///|
#borrow(out)
extern "C" fn sel_time_part_ffi(
  stamp : UInt32,
  date : Int32,
  out : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonipmi_sel_time_part"

///|
let sensor_type_names : Array[String] = [
  "reserved", "Temperature", "Voltage", "Current", "Fan", "Physical Security", "Platform Security",
  "Processor", "Power Supply", "Power Unit", "Cooling Device", "Other", "Memory",
  "Drive Slot / Bay", "POST Memory Resize", "System Firmwares", "Event Logging Disabled",
  "Watchdog1", "System Event", "Critical Interrupt", "Button", "Module / Board",
  "Microcontroller", "Add-in Card", "Chassis", "Chip Set", "Other FRU", "Cable / Interconnect",
  "Terminator", "System Boot Initiated", "Boot Error", "OS Boot", "OS Critical Stop",
  "Slot / Connector", "System ACPI Power State", "Watchdog2", "Platform Alert", "Entity Presence",
  "Monitor ASIC", "LAN", "Management Subsys Health", "Battery", "Session Audit",
  "Version Change", "FRU State",
]

///|
fn sel_sensor_type(code : Int32) -> String raise {
  if code >= 0 && code < sensor_type_names.length() {
    sensor_type_names[code]
  } else if code < 0xc0 {
    "Unknown"
  } else {
    raise CliError("unsupported OEM sensor type")
  }
}

///|
fn sel_time_part(stamp : UInt32, date : Bool) -> Bytes raise {
  if stamp == 0xffffffffU {
    return b"Unspecified"
  }
  let out : FixedArray[Byte] = FixedArray::make(80, 0)
  let length = sel_time_part_ffi(
    stamp,
    if date {
      1
    } else {
      0
    },
    out,
    out.length(),
  )
  guard length > 0 && length < out.length() else {
    raise CliError("SEL timestamp could not be formatted")
  }
  Bytes::from_array(out[:length])
}

///|
fn sel_append(output : Array[Byte], data : Bytes) -> Unit {
  output.append(data.to_array())
}

///|
fn sel_timestamp(stamp : UInt32) -> Bytes raise {
  if stamp == 0U || stamp == 0xffffffffU {
    b"Not Available"
  } else {
    boot_timestamp(stamp, context="SEL")
  }
}

///|
fn sel_info_text(
  info : @ipmi.SelInfo,
  allocation : @ipmi.SelAllocationInfo?,
) -> Bytes raise {
  let output : Array[Byte] = []
  let version = info.version
  let compliance = if version == 0x51 || version == 0x02 {
    "v1.5, v2 compliant"
  } else {
    "Unknown"
  }
  let entries_bytes = info.entries * 16
  let total = info.free_space + entries_bytes
  let percent = if total >= 65535 {
    "unknown"
  } else {
    let value = if entries_bytes == 0 || total <= 0 {
      0
    } else {
      entries_bytes * 100 / total
    }
    "\{value}%"
  }
  let commands = []
  if (info.operations & 8) != 0 {
    commands.push("'Delete'")
  }
  if (info.operations & 4) != 0 {
    commands.push("'Partial Add'")
  }
  if (info.operations & 2) != 0 {
    commands.push("'Reserve'")
  }
  if (info.operations & 1) != 0 {
    commands.push("'Get Alloc Info'")
  }
  let supported = if commands.is_empty() {
    "None"
  } else {
    commands.join(" ") + " "
  }
  sel_append(
    output,
    @utf8.encode(
      "SEL Information\n" +
      "Version          : \{version & 15}.\{(version >> 4) & 15} (\{compliance})\n" +
      "Entries          : \{info.entries}\n" +
      "Free Space       : \{info.free_space} bytes \{if info.free_space == 65535 { "or more" } else { "" }}\n" +
      "Percent Used     : \{percent}\n" +
      "Last Add Time    : ",
    ),
  )
  sel_append(output, sel_timestamp(info.last_addition))
  sel_append(output, @utf8.encode("\nLast Del Time    : "))
  sel_append(output, sel_timestamp(info.last_erase))
  sel_append(
    output,
    @utf8.encode(
      "\nOverflow         : \{if (info.operations & 128) != 0 { "true" } else { "false" }}\n" +
      "Supported Cmds   : \{supported}\n",
    ),
  )
  if allocation is Some(value) {
    sel_append(
      output,
      @utf8.encode(
        "# of Alloc Units : \{value.alloc_units}\n" +
        "Alloc Unit Size  : \{value.alloc_unit_size}\n" +
        "# Free Units     : \{value.free_units}\n" +
        "Largest Free Blk : \{value.largest_free_block}\n" +
        "Max Record Size  : \{value.max_record_size}\n",
      ),
    )
  }
  Bytes::from_array(output)
}

///|
async fn run_sel_info(client : @ipmi.Client) -> Unit {
  let info = client.sel_info()
  let allocation = if (info.operations & 1) != 0 {
    Some(client.sel_allocation_info())
  } else {
    None
  }
  @stdio.stdout.write(sel_info_text(info, allocation))
}

///|
fn sel_text(output : Array[Byte], text : String) -> Unit {
  sel_append(output, @utf8.encode(text))
}

///|
fn sel_raw_u32(raw : Bytes, at : Int32) -> UInt32 {
  raw[at].to_uint() |
  (raw[at + 1].to_uint() << 8) |
  (raw[at + 2].to_uint() << 16) |
  (raw[at + 3].to_uint() << 24)
}

///|
fn sel_raw_hex(raw : Bytes, start : Int32, end : Int32) -> String {
  let parts = []
  for index in start..<end {
    parts.push(raw[index].to_hex())
  }
  parts.join("")
}

///|
fn sel_record_text(record : @ipmi.SelRecord, csv : Bool) -> Bytes raise {
  let output : Array[Byte] = []
  let separator = if csv { "," } else { " | " }
  let id = record.record_id.to_string(radix=16)
  sel_text(output, if csv { id + "," } else { id.pad_start(4, ' ') + " | " })
  let kind = record.record_type
  if kind == 0xf0 {
    raise CliError("Linux kernel panic SEL records are not implemented")
  }
  let raw = record.raw
  if kind < 0xe0 {
    let stamp = sel_raw_u32(raw, 3)
    if stamp < 0x20000000U {
      sel_text(
        output,
        if csv {
          " Pre-Init ," + stamp.to_string().pad_start(10, '0') + ","
        } else {
          " Pre-Init  |" + stamp.to_string().pad_start(10, '0') + "| "
        },
      )
    } else {
      sel_append(output, sel_time_part(stamp, true))
      sel_text(output, separator)
      sel_append(output, sel_time_part(stamp, false))
      sel_text(output, separator)
    }
  } else if csv {
    sel_text(output, ",,")
  }
  if kind >= 0xc0 {
    sel_text(output, "OEM record \{kind.to_string(radix=16)}" + separator)
    if kind <= 0xdf {
      sel_text(
        output,
        sel_raw_hex(raw, 9, 10) +
        sel_raw_hex(raw, 8, 9) +
        sel_raw_hex(raw, 7, 8),
      )
      sel_text(output, separator)
      sel_text(output, sel_raw_hex(raw, 10, 16))
    } else {
      sel_text(output, sel_raw_hex(raw, 3, 16))
    }
    sel_text(output, "\n")
    return Bytes::from_array(output)
  }
  guard record.event() is Some(event) else {
    raise CliError("unsupported SEL record type")
  }
  if event.event_type == 1 &&
    (event.event_data[1].to_int() != 0 || event.event_data[2].to_int() != 0) {
    raise CliError("threshold event data is not implemented")
  }
  let description = match event.threshold_description() {
    Some(text) => text
    None =>
      match event.discrete_description() {
        Some(text) => text
        None => raise CliError("unsupported SEL event interpretation")
      }
  }
  let description = if description.has_suffix("going low") {
    description + " "
  } else {
    description
  }
  let sensor = sel_sensor_type(event.sensor_type) +
    (if event.sensor_number == 0 {
      ""
    } else {
      " #0x" + sensor_hex(event.sensor_number, 2)
    })
  sel_text(output, sensor + separator + description + separator)
  sel_text(
    output,
    (if event.deassertion { "Deasserted" } else { "Asserted" }) + "\n",
  )
  Bytes::from_array(output)
}

///|
fn sel_list_text(
  records : ArrayView[@ipmi.SelRecord],
  csv : Bool,
) -> Bytes raise {
  let output : Array[Byte] = []
  for record in records {
    sel_append(output, sel_record_text(record, csv))
  }
  Bytes::from_array(output)
}

///|
async fn run_sel_list(
  client : @ipmi.Client,
  selection : SelSelection,
  csv : Bool,
) -> Unit {
  let records = match selection {
    First(count) =>
      client.sel_first_records(count, max_records=256, timeout_ms=10000)
    _ => client.sel_records(max_records=256, timeout_ms=10000)
  }
  if records.is_empty() {
    @stdio.stderr.write("SEL has no entries\n")
    return
  }
  let start = match selection {
    Last(count) if count > 0 => records.length() - count.min(records.length())
    _ => 0
  }
  @stdio.stdout.write(sel_list_text(records[start:], csv))
}
