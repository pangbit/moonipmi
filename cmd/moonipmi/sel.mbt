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
  @io.Writer::write(@stdio.stdout, sel_info_text(info, allocation))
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
fn sel_current_sdr_label(
  event : @ipmi.SelEvent,
  sdrs : Array[@ipmi.SdrRecord],
) -> String? {
  guard event.revision == 4 && event.generator_id == 0x20 else { return None }
  let mut found = None
  for record in sdrs {
    let (type_at, event_at, sharing_at) = match record.record_type {
      1 => (7, 8, None)
      2 => (7, 8, Some(18))
      3 => (5, 6, Some(7))
      _ => continue
    }
    let data = record.data
    if data.length() <= event_at ||
      data[0] != 0x20 ||
      (data[1] & 0xf3) != 0 ||
      data[type_at].to_int() != event.sensor_type ||
      data[event_at].to_int() != event.event_type {
      continue
    }
    let offset = event.sensor_number - data[2].to_int()
    let count = match sharing_at {
      Some(i) if data.length() > i => (data[i].to_int() & 15).max(1)
      _ => 1
    }
    if offset < 0 || offset >= count {
      continue
    }
    if found is Some(_) {
      return None
    }
    let name = if record.record_type == 3 {
      guard count == 1 else { return None }
      sdr_metadata_name(data, 11, "Event-Only", "sensor") catch {
        _ => return None
      }
    } else {
      let decoded = try {
        if count > 1 {
          Some(record.sensor_instances()[offset])
        } else {
          record.sensor()
        }
      } catch {
        _ => return None
      }
      guard decoded is Some(sensor) && !sensor.raw_name.is_empty() &&
        sensor.name is Some(name) else {
        return None
      }
      name
    }
    if name.is_empty() {
      return None
    }
    found = Some(name)
  }
  found
}

///|
fn sel_csv_sensor_cell(value : String) -> String {
  if !value.contains(",") && !value.contains("\"") {
    return value
  }
  let pieces = []
  for c in value {
    pieces.push(if c == '"' { "\"\"" } else { c.to_string() })
  }
  "\"" + pieces.join("") + "\""
}

///|
fn sel_trigger_threshold_without_reading(data : Bytes) -> Byte? {
  guard (data[0] & 0xf0) == 0x10 && data[1] == 0xff else { return None }
  Some(data[2])
}

///|
fn sel_list_threshold_data_supported(event : @ipmi.SelEvent) -> Bool {
  let flags = event.event_data[0].to_int()
  let reading_kind = flags >> 6
  let threshold_kind = (flags >> 4) & 3
  let absent = fn(raw : Byte) { raw == 0 || raw == 0xff }
  match (reading_kind, threshold_kind) {
    (0, 0) => absent(event.event_data[1]) && absent(event.event_data[2])
    (0, 1) => sel_trigger_threshold_without_reading(event.event_data) is Some(_)
    (1, 0) => absent(event.event_data[2])
    (1, 1) => true
    _ => false
  }
}

///|
fn sel_record_text(
  record : @ipmi.SelRecord,
  csv : Bool,
  sdrs~ : Array[@ipmi.SdrRecord] = [],
  show_zero_sensor~ : Bool = false,
) -> Bytes raise {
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
  if event.event_type == 1 && !sel_list_threshold_data_supported(event) {
    raise CliError("unsupported SEL threshold event data")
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
    (if event.sensor_number == 0 && !show_zero_sensor {
      ""
    } else {
      " #0x" + sensor_hex(event.sensor_number, 2)
    })
  let sensor = match sel_current_sdr_label(event, sdrs) {
    Some(name) => sensor + " (current SDR: " + name + ")"
    None => sensor
  }
  sel_text(
    output,
    (if csv { sel_csv_sensor_cell(sensor) } else { sensor }) +
    separator +
    description +
    separator,
  )
  sel_text(
    output,
    (if event.deassertion { "Deasserted" } else { "Asserted" }) + "\n",
  )
  Bytes::from_array(output)
}

///|
fn ipmi_timestamp_class(stamp : UInt32) -> String {
  match @ipmi.sel_time(stamp) {
    Relative(_) => "relative (no calendar time)"
    UnixSeconds(_) => "Unix seconds"
    Unspecified => "unspecified"
  }
}

///|
async fn run_sel_time_utc_offset(client : @ipmi.Client) -> Unit {
  let value = match client.sel_clock_utc_offset_minutes() {
    Some(offset) => offset.to_string()
    None => "unspecified"
  }
  @io.Writer::write(@stdio.stdout, "SEL clock UTC offset (minutes): \{value}\n")
}

///|
fn sel_get_text(
  record : @ipmi.SelRecord,
  csv : Bool,
  show_capture_details~ : Bool = false,
) -> Bytes raise {
  let id = "0x" + sensor_hex(record.record_id, 4)
  let kind = "0x" + sensor_hex(record.record_type, 2)
  let raw = sel_raw_hex(record.raw, 0, record.raw.length())
  if csv {
    return @utf8.encode("\{id},\{kind},\{raw}\n")
  }
  let output : Array[Byte] = []
  sel_text(output, "SEL Record ID    : \{id}\n")
  sel_text(output, "Record Type      : \{kind}\n")
  sel_text(output, "Raw Record       : \{raw}\n")
  if record.event() is Some(event) {
    let generator = "0x" + sensor_hex(event.generator_id, 4)
    let number = "0x" + sensor_hex(event.sensor_number, 2)
    let event_type = "0x" + sensor_hex(event.event_type, 2)
    let direction = if event.deassertion { "Deasserted" } else { "Asserted" }
    sel_text(output, "Timestamp (raw)  : \{event.timestamp}\n")
    sel_text(
      output,
      "Timestamp class  : \{ipmi_timestamp_class(event.timestamp)}\n",
    )
    sel_text(output, "Generator ID     : \{generator}\n")
    if show_capture_details {
      match event.generator_source() {
        Some(IpmbGenerator(address_7bit~, channel~, lun~)) =>
          sel_text(
            output,
            "Generator Source : IPMB address 0x\{address_7bit.to_hex()} (7-bit), channel \{channel}, LUN \{lun}\n",
          )
        Some(SoftwareGenerator(id~, channel~)) =>
          sel_text(
            output,
            "Generator Source : System software ID 0x\{id.to_hex()}, channel \{channel}\n",
          )
        None => ()
      }
    }
    sel_text(output, "Event Revision   : \{event.revision}\n")
    sel_text(
      output,
      "Sensor Type      : 0x\{sensor_hex(event.sensor_type, 2)}\n",
    )
    if event.revision == 4 &&
      event.sensor_type > 0 &&
      event.sensor_type < sensor_type_names.length() {
      let name = sensor_type_names[event.sensor_type]
      sel_text(output, "Sensor Type Name : \{name}\n")
    }
    sel_text(output, "Sensor Number    : \{number}\n")
    sel_text(output, "Event Type       : \{event_type}\n")
    sel_text(output, "Event Direction  : \{direction}\n")
    sel_text(
      output,
      "Event Data       : \{sel_raw_hex(event.event_data, 0, 3)}\n",
    )
    let description = if event.event_type == 1 {
      event.threshold_description()
    } else {
      event.discrete_description()
    }
    if description is Some(text) {
      sel_text(output, "Description      : \{text}\n")
    }
    let trigger_threshold = match event.threshold_samples() {
      Some(samples) => {
        sel_text(
          output,
          "Trigger Reading Raw   : 0x\{samples.trigger_reading.to_hex()}\n",
        )
        samples.trigger_threshold
      }
      None if event.event_type == 1 && description is Some(_) =>
        sel_trigger_threshold_without_reading(event.event_data)
      None => None
    }
    if trigger_threshold is Some(raw_threshold) {
      sel_text(output, "Trigger Threshold Raw : 0x\{raw_threshold.to_hex()}\n")
    }
    if event.generic_context() is Some(context) {
      if context.severity is Some(severity) {
        sel_text(output, "Event Severity   : \{severity}\n")
      }
      if context.previous_state is Some(previous) {
        sel_text(output, "Previous State   : \{previous}\n")
      }
    }
    if event.psu_configuration_issue() is Some(issue) {
      let detail = match issue {
        VendorMismatch => "Vendor compatibility mismatch"
        RevisionMismatch => "Supply revision mismatch"
        AssociatedProcessorMissing => "Associated processor missing"
        CapacityMismatch => "Supply wattage rating mismatch"
        VoltageMismatch => "Supply voltage rating mismatch"
      }
      sel_text(output, "Event Qualifier  : \{detail}\n")
    }
    if event.firmware_detail() is Some(detail) {
      sel_text(output, "Firmware Detail  : \{detail}\n")
    }
    if event.reported_memory_spare_module() is Some(module_code) {
      sel_text(
        output,
        "Memory Module Code: 0x\{module_code.to_hex()} (reported, relative to sensor entity)\n",
      )
    }
    if event.logged_sel_fill_percent() is Some(percent) {
      sel_text(output, "Logged SEL fill  : \{percent.to_int()}%\n")
    }
    if event.machine_check_logging_scope() is Some(scope) {
      let description = match scope {
        AllProcessorSensors => "all processor sensors (no processor field)"
        ProcessorEntityInstance(number) => "processor entity instance 0x\{number.to_hex()}"
        VendorProcessorNumber(number) => "vendor processor number 0x\{number.to_hex()}"
        UnclassifiedProcessor(number~, qualifier_raw~) =>
          "raw processor code 0x\{number.to_hex()}, qualifier 0x\{qualifier_raw.to_hex()} (uninterpreted)"
      }
      sel_text(output, "MCE Scope (reported): \{description}\n")
    }
    if event.auxiliary_log_event() is Some(history) {
      let log = history.log_kind().map(sel_auxiliary_log_name).unwrap_or("unrecognized")
      let action = history.action_label().unwrap_or("unrecognized")
      let action_code = sensor_hex(history.action_code.to_int(), 1)
      let log_code = sensor_hex(history.log_code.to_int(), 1)
      sel_text(output, "Auxiliary Log Code: \{log} (0x\{log_code})\n")
      sel_text(output, "Auxiliary Action  : \{action} (0x\{action_code})\n")
    }
    if event.prepared_pef_actions() is Some(mask) {
      let actions = mask.prepared_actions().map(action => match action {
        PefAlert => "alert"
        PefPowerOff => "power off"
        PefReset => "reset"
        PefPowerCycle => "power cycle"
        PefOemAction => "OEM action"
        PefDiagnosticInterrupt => "diagnostic interrupt"
      })
      let descriptions = if actions.is_empty() { "no standard action bits" } else { actions.join(", ") }
      sel_text(
        output,
        "Prepared PEF Actions: \{descriptions} (raw 0x\{mask.raw.to_hex()}; outcome unknown)\n",
      )
      if mask.reserved_bits() != 0 {
        sel_text(output, "PEF Reserved Mask   : 0x\{mask.reserved_bits().to_hex()}\n")
      }
    }
    if event.chipset_power_failure() is Some(context) {
      if context.requested_raw is Some(code) {
        let label = context.requested_label().unwrap_or("unrecognized")
        sel_text(
          output,
          "Requested Power   : \{label} (raw 0x\{code.to_hex()})\n",
        )
      }
      if context.at_request_raw is Some(code) {
        let label = context.at_request_label().unwrap_or("unrecognized")
        sel_text(
          output,
          "Power at Request  : \{label} (raw 0x\{code.to_hex()})\n",
        )
      }
    }
    if event.restart_context() is Some(context) {
      if context.cause_raw is Some(code) {
        let label = context.cause_label().unwrap_or("unrecognized")
        sel_text(
          output,
          "Restart Cause Code: \{label} (raw 0x\{code.to_hex()})\n",
        )
      }
      if context.channel_raw is Some(code) {
        sel_text(output, "Restart Channel Raw: 0x\{code.to_hex()} (reported)\n")
      }
    }
    if event.reported_clock_sync_marker() is Some(marker) {
      let clock = match marker.clock {
        SelLogClock => "SEL"
        SdrRepositoryClock => "SDR repository"
      }
      let position = if marker.second_of_pair {
        "second of pair"
      } else {
        "first of pair"
      }
      sel_text(output, "Clock Marker      : \{clock}, \{position} (reported)\n")
    }
    if event.slot_context() is Some(context) {
      if context.slot_type_code is Some(code) {
        let label = context.slot_type_label().unwrap_or("unrecognized")
        sel_text(output, "Slot Type        : \{label} (0x\{code.to_hex()})\n")
      }
      if context.slot_number is Some(number) {
        sel_text(output, "Slot Number      : \{number.to_int()}\n")
      }
    }
    if event.watchdog2_context() is Some(context) {
      let interrupt = context.interrupt_label().unwrap_or("unrecognized")
      let timer_use = context.timer_use_label().unwrap_or("unrecognized")
      let interrupt_raw = sensor_hex(context.interrupt_code.to_int(), 1)
      let use_raw = sensor_hex(context.timer_use_code.to_int(), 1)
      sel_text(
        output,
        "Watchdog Interrupt: \{interrupt} (0x\{interrupt_raw})\n",
      )
      sel_text(output, "Watchdog Timer Use: \{timer_use} (0x\{use_raw})\n")
    }
    if event.reported_affected_sensor_number() is Some(number) {
      sel_text(output, "Affected Sensor   : 0x\{number.to_hex()} (reported)\n")
    }
    if event.reported_logical_fru_failure() is Some(target) {
      let id = target.device_id.to_hex()
      let lun = target.lun.to_int()
      sel_text(
        output,
        "Reported FRU ID   : 0x\{id} (LUN \{lun}, event controller only)\n",
      )
    }
    if show_capture_details &&
      event.reported_physical_fru_failure() is Some(target) {
      let address = target.address_7bit.to_hex()
      let lun = target.lun.to_int()
      let bus = target.private_bus_id.to_int()
      sel_text(
        output,
        "Reported FRU Address: 0x\{address} (7-bit, LUN \{lun}, private bus field \{bus})\n",
      )
    }
    if event.version_change_context() is Some(context) {
      if context.change_type_code is Some(code) {
        let label = context.change_type_label().unwrap_or("unrecognized")
        sel_text(output, "Change Type       : \{label} (0x\{code.to_hex()})\n")
      }
      if context.successful is Some(success) {
        let result = if success { "successful" } else { "unsuccessful" }
        sel_text(output, "Change Result     : \{result} (reported)\n")
      }
    }
    if event.fru_state_context() is Some(context) {
      let previous = context.previous_state_label().unwrap_or("not established")
      let prev_raw = sensor_hex(context.previous_state_code.to_int(), 1)
      let cause = context.cause_label().unwrap_or("unrecognized")
      let cause_raw = sensor_hex(context.cause_code.to_int(), 1)
      sel_text(output, "Prior FRU State   : \{previous} (0x\{prev_raw})\n")
      sel_text(output, "FRU Change Cause  : \{cause} (0x\{cause_raw})\n")
    }
  }
  Bytes::from_array(output)
}

///|
fn sel_capture_record_text(record : @ipmi.SelRecord, csv : Bool) -> Bytes raise {
  let base = sel_get_text(record, csv, show_capture_details=true)
  if csv {
    return base
  }
  let annotation = match record.oem_body() {
    Some(Timestamped(timestamp~, manufacturer_raw~, payload~)) =>
      "OEM Timestamp (raw) : \{timestamp}\n" +
      "OEM Timestamp class : \{ipmi_timestamp_class(timestamp)}\n" +
      "OEM Manufacturer field (raw): 0x\{sensor_hex(manufacturer_raw, 6)}\n" +
      "OEM Payload (raw): \{sel_raw_hex(payload, 0, payload.length())}\n"
    Some(Untimed(payload)) =>
      "OEM Timestamp      : not stored by this format\n" +
      "OEM Payload (raw): \{sel_raw_hex(payload, 0, payload.length())}\n"
    None => ""
  }
  base + @utf8.encode(annotation)
}

///|
async fn run_sel_writeraw(client : @ipmi.Client, path : String) -> Int32 {
  let records = client.sel_records()
  if records.is_empty() {
    @io.Writer::write(@stdio.stderr, "SEL has no entries\n")
    return 0
  }
  let capture = Buffer(capacity=16 * records.length())
  for record in records {
    capture.write_bytesview(record.raw[:])
  }
  if !save_new_local_capture(path, capture.contents(), "SEL capture") {
    return 1
  }
  @io.Writer::write(
    @stdio.stdout,
    "Saved \{records.length()} SEL records to '\{path}'\n",
  )
  0
}

///|
async fn run_sel_readraw(
  path : String,
  csv : Bool,
  json~ : SelCaptureJsonMode?,
) -> Unit {
  let raw = read_local_capture(path, 65536L, "SEL capture")
  let records = @ipmi.decode_sel_capture(raw)
  if json is Some(mode) {
    @io.Writer::write(@stdio.stdout, saved_sel_json(records, mode))
    return
  }
  if records.is_empty() {
    @io.Writer::write(@stdio.stderr, "SEL capture is empty\n")
    return
  }
  let output : Array[Byte] = []
  for i, record in records {
    if !csv && i > 0 {
      sel_append(output, b"\n")
    }
    sel_append(output, sel_capture_record_text(record, csv))
  }
  @io.Writer::write(@stdio.stdout, Bytes::from_array(output))
}

///|
async fn run_sel_compare_captures(before : String, after : String, as_json~ : Bool) -> Unit {
  let old = read_local_capture(before, 65536L, "before SEL capture")
  let current = read_local_capture(after, 65536L, "after SEL capture")
  let diff = @ipmi.compare_sel_captures(old, current)
  if as_json {
    let row = fn(value : @ipmi.SelRecord) {
      capture_diff_json_row(value.record_id, value.record_type, value.raw)
    }
    @io.Writer::write(@stdio.stdout, capture_diff_json(
      "sel", diff.exact_matches, diff.only_before.map(row), diff.only_after.map(row),
    ))
    return
  }
  let output : Array[String] = ["Exact matching rows: \{diff.exact_matches}\n"]
  for
    (side, records) in [
      ("before", diff.only_before),
      ("after", diff.only_after),
    ] {
    output.push("Only in \{side} capture: \{records.length()}\n")
    for record in records {
      let id = sensor_hex(record.record_id, 4)
      let kind = sensor_hex(record.record_type, 2)
      let raw = sel_raw_hex(record.raw, 0, record.raw.length())
      output.push("  0x\{id} 0x\{kind} \{raw}\n")
    }
  }
  @io.Writer::write(@stdio.stdout, output.join(""))
}

///|
fn sel_list_text(
  records : ArrayView[@ipmi.SelRecord],
  csv : Bool,
  sdrs~ : Array[@ipmi.SdrRecord] = [],
  show_zero_sensor~ : Bool = false,
) -> Bytes raise {
  let output : Array[Byte] = []
  for record in records {
    sel_append(output, sel_record_text(record, csv, sdrs~, show_zero_sensor~))
  }
  Bytes::from_array(output)
}

///|
async fn run_sel_list(
  client : @ipmi.Client,
  selection : SelSelection,
  csv : Bool,
  extended~ : Bool,
) -> Unit {
  let output : Bytes? = @async.with_timeout(10000, async fn() {
    let records = match selection {
      First(count) =>
        client.sel_first_records(count, max_records=256, timeout_ms=10000)
      _ => client.sel_records(max_records=256, timeout_ms=10000)
    }
    if records.is_empty() {
      return None
    }
    let start = match selection {
      Last(count) if count > 0 => records.length() - count.min(records.length())
      _ => 0
    }
    let selected = records[start:]
    let mut sdrs = []
    if extended {
      for record in selected {
        if record.event() is Some(event) &&
          event.revision == 4 &&
          event.generator_id == 0x20 {
          sdrs = client.sdr_records(max_records=64)
          break
        }
      }
    }
    Some(sel_list_text(selected, csv, sdrs~, show_zero_sensor=extended))
  })
  match output {
    Some(rows) => @io.Writer::write(@stdio.stdout, rows)
    None => @io.Writer::write(@stdio.stderr, "SEL has no entries\n")
  }
}
