///|
#borrow(out)
extern "C" fn fru_timestamp_ffi(
  minutes : UInt32,
  out : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonipmi_fru_timestamp"

///|
let chassis_type_names : Array[String] = [
  "Unspecified", "Other", "Unknown", "Desktop", "Low Profile Desktop", "Pizza Box",
  "Mini Tower", "Tower", "Portable", "LapTop", "Notebook", "Hand Held", "Docking Station",
  "All in One", "Sub Notebook", "Space-saving", "Lunch Box", "Main Server Chassis",
  "Expansion Chassis", "SubChassis", "Bus Expansion Chassis", "Peripheral Chassis",
  "RAID Chassis", "Rack Mount Chassis", "Sealed-case PC", "Multi-system Chassis",
  "CompactPCI", "AdvancedTCA", "Blade", "Blade Enclosure",
]

///|
fn fru_timestamp(minutes : Int32) -> Bytes raise {
  if minutes == 0 {
    return b"Unspecified"
  }
  let out : FixedArray[Byte] = FixedArray::make(80, 0)
  let length = fru_timestamp_ffi(
    minutes.reinterpret_as_uint(),
    out,
    out.length(),
  )
  guard length > 0 && length < out.length() else {
    raise CliError("FRU manufacturing timestamp could not be formatted")
  }
  Bytes::from_array(out[:length])
}

///|
fn fru_append(output : Array[Byte], data : Bytes) -> Unit {
  output.append(data.to_array())
}

///|
fn fru_line(output : Array[Byte], label : String, value : String) -> Unit {
  fru_append(output, @utf8.encode(" \{label.pad_end(22, ' ')}: \{value}\n"))
}

///|
fn fru_field_line(
  output : Array[Byte],
  label : String,
  field : @ipmi.FruField,
) -> Unit raise {
  let text = match field.text {
    Some(text) => text
    None if field.raw.is_empty() => return
    None if field.encoding == 0 =>
      [ for byte in field.raw => byte.to_hex() ].join("")
    None => raise CliError("unsupported FRU field encoding")
  }
  if !text.is_empty() {
    fru_line(output, label, text)
  }
}

///|
fn fru_area_fields(
  output : Array[Byte],
  area : @ipmi.FruArea,
  labels : Array[String],
  extra_label : String,
  extra_start : Int32,
) -> Unit raise {
  for i in 0..<labels.length() {
    fru_field_line(output, labels[i], area.fields[i])
  }
  for i in extra_start..<area.fields.length() {
    fru_field_line(output, extra_label, area.fields[i])
  }
}

///|
fn fru_print_text(
  inventory : @ipmi.FruInventory,
  label_binary_identity~ : Bool = false,
) -> Bytes raise {
  let output : Array[Byte] = []
  if inventory.chassis is Some(area) {
    let kind = area.chassis_type.unwrap()
    let name = if kind >= 0 && kind < chassis_type_names.length() {
      chassis_type_names[kind]
    } else {
      "Unknown"
    }
    fru_line(output, "Chassis Type", name)
    fru_area_fields(
      output,
      area,
      ["Chassis Part Number", "Chassis Serial"],
      "Chassis Extra",
      2,
    )
  }
  if inventory.board is Some(area) {
    fru_append(output, @utf8.encode(" Board Mfg Date        : "))
    fru_append(output, fru_timestamp(area.manufacturing_minutes.unwrap()))
    fru_append(output, b"\n")
    fru_area_fields(
      output,
      area,
      ["Board Mfg", "Board Product", "Board Serial", "Board Part Number"],
      "Board Extra",
      5,
    )
  }
  if inventory.product is Some(area) {
    let identity_label = fn(label : String, index : Int32) {
      if label_binary_identity && area.fields[index].encoding == 0 {
        "\{label} (raw hex)"
      } else {
        label
      }
    }
    fru_area_fields(
      output,
      area,
      [
        "Product Manufacturer", "Product Name", "Product Part Number", "Product Version",
        identity_label("Product Serial", 4), identity_label("Product Asset Tag", 5),
      ],
      "Product Extra",
      7,
    )
  }
  Bytes::from_array(output)
}

///|
fn fru_file_ids_text(inventory : @ipmi.FruInventory) -> Bytes raise {
  let output : Array[Byte] = []
  if inventory.board is Some(area) {
    fru_field_line(output, "Board FRU ID", area.fields[4])
  }
  if inventory.product is Some(area) {
    fru_field_line(output, "Product FRU ID", area.fields[6])
  }
  Bytes::from_array(output)
}

///|
async fn run_fru_print(client : @ipmi.Client, argument : String) -> Int32 {
  if argument == "help" {
    @io.Writer::write(@stdio.stderr, "fru print [fru id] - print information about FRU(s)\n")
    return 0
  }
  let parsed = Ok(number(argument, 0, 254)) catch { error => Err(error) }
  guard parsed is Ok(device_id) else {
    @io.Writer::write(@stdio.stderr,
      "FRU ID '\{argument}' is either invalid or out of range.\n",
    )
    return 1
  }
  let inventory = client.fru_inventory(device_id.to_byte())
  @io.Writer::write(@stdio.stdout, fru_print_text(inventory))
  0
}

///|
fn fru_power_text(
  source : String,
  supplies : Array[@ipmi.FruPowerSupply],
) -> Bytes {
  guard !supplies.is_empty() else {
    return @utf8.encode("\{source}: no Power Supply Information records\n")
  }
  let output : Array[Byte] = []
  for i, supply in supplies {
    let lines = [
      "\{source} Power Supply Information #\{i + 1}",
      "  Rated capacity : \{supply.capacity_watts} W",
      "  Peak input     : \{if supply.peak_va is Some(va) { "\{va} VA" } else { "Unspecified" }}",
      "  Peak output    : \{if supply.peak_watts is Some(watts) && supply.peak_hold_seconds is Some(seconds) { "\{watts} W for \{seconds} s" } else { "Unspecified" }}",
      "  Hot-swap rated : \{if supply.hot_swap { "Yes" } else { "No" }}",
    ]
    fru_append(output, @utf8.encode(lines.join("\n") + "\n"))
  }
  Bytes::from_array(output)
}

///|
async fn run_fru_read(client : @ipmi.Client, id : Byte, path : String) -> Int32 {
  let image = client.fru_inventory(id).raw
  if !save_new_local_capture(path, image, "FRU image") {
    return 1
  }
  @io.Writer::write(
    @stdio.stdout,
    "Fru Size         : \{image.length()} bytes\nDone\n",
  )
  0
}

///|
async fn run_fru_power(client : @ipmi.Client, id : Byte) -> Unit {
  let inventory = client.fru_inventory(id)
  @io.Writer::write(@stdio.stdout,
    fru_power_text("FRU ID \{id.to_int()}", inventory.power_supplies()),
  )
}

///|
fn fru_rail_kind_text(kind : @ipmi.FruPowerRailKind) -> String {
  match kind {
    DcOutput => "DC Output"
    ExtendedDcOutput => "Extended DC Output"
    DcLoad => "DC Load"
    ExtendedDcLoad => "Extended DC Load"
  }
}

///|
fn fru_rail_text(source : String, rails : Array[@ipmi.FruPowerRail]) -> Bytes {
  guard !rails.is_empty() else {
    return @utf8.encode("\{source}: no DC rail records\n")
  }
  let output : Array[Byte] = []
  for rail in rails {
    let kind = fru_rail_kind_text(rail.kind)
    let number = match rail.number {
      Some(value) => value.to_string()
      None => "Unspecified"
    }
    let lines = [
      "\{source} \{kind} (output \{number})",
      "  Nominal voltage : \{rail.nominal_mv} mV",
      "  Current range   : \{rail.min_current_ma}..\{rail.max_current_ma} mA",
      "  Ripple rating   : \{rail.ripple_mv} mV",
    ]
    if rail.standby is Some(value) {
      lines.push("  Standby output  : \{if value { "Yes" } else { "No" }}")
    }
    fru_append(output, @utf8.encode(lines.join("\n") + "\n"))
  }
  Bytes::from_array(output)
}

///|
fn fru_rail_voltage_text(specs : Array[@ipmi.FruRailVoltageSpec]) -> Bytes {
  guard !specs.is_empty() else { return b"FRU image: no DC rail records\n" }
  let output : Array[String] = []
  for rail in specs {
    let kind = fru_rail_kind_text(rail.kind)
    let number = match rail.number {
      Some(id) => id.to_string()
      None => "unspecified"
    }
    let (first, second) = match rail.kind {
      DcOutput | ExtendedDcOutput =>
        ("Maximum negative voltage field", "Maximum positive voltage field")
      DcLoad | ExtendedDcLoad =>
        ("Specified minimum voltage field", "Specified maximum voltage field")
    }
    output.append([
      "FRU image \{kind} voltage fields (output \{number})",
      "  Nominal voltage: \{rail.nominal_mv} mV",
      "  \{first}: \{rail.first_field_mv} mV",
      "  \{second}: \{rail.second_field_mv} mV",
    ])
  }
  @utf8.encode(output.join("\n") + "\n")
}

///|
async fn run_fru_rails(client : @ipmi.Client, id : Byte) -> Unit {
  @io.Writer::write(@stdio.stdout,
    fru_rail_text(
      "FRU ID \{id.to_int()}",
      client.fru_inventory(id).power_rails(),
    ),
  )
}

///|
fn fru_power_input_text(specs : Array[@ipmi.FruPowerInput]) -> Bytes {
  guard !specs.is_empty() else {
    return b"FRU image: no Power Supply Information records\n"
  }
  let output : Array[String] = []
  for i, input in specs {
    let r1 = input.range1
    let r2 = match input.range2 {
      Some(r) => "\{r.low_mv}..\{r.high_mv} mV"
      None => "not recorded"
    }
    let frequency = match input.frequency_hz {
      Some((low, high)) => "\{low}..\{high} Hz"
      None => "DC only (recorded 0/0)"
    }
    let inrush = if input.inrush_amps is Some(amps) &&
      input.inrush_ms is Some(ms) {
      "\{amps} A for \{ms} ms"
    } else {
      "unspecified"
    }
    output.append([
      "FRU image Power Supply Input #\{i + 1}",
      "  Input voltage range 1 : \{r1.low_mv}..\{r1.high_mv} mV",
      "  Input voltage range 2 : \{r2}",
      "  Input frequency range : \{frequency}",
      "  Inrush rating         : \{inrush}",
      "  Dropout tolerance     : \{input.dropout_ms} ms",
    ])
  }
  @utf8.encode(output.join("\n") + "\n")
}

///|
fn fru_power_signal_text(signals : Array[@ipmi.FruPowerSignal]) -> Bytes {
  guard !signals.is_empty() else {
    return b"FRU image: no Power Supply Information records\n"
  }
  let output : Array[String] = []
  for i, signal in signals {
    let mode = match signal.mode() {
      PowerSignalNotAdvertised => "not advertised"
      PowerSignalDigital(fails_when_asserted~) =>
        if fails_when_asserted {
          "digital, asserted indicates failure"
        } else {
          "digital, deasserted indicates failure"
        }
      PowerSignalTachometer(pulses_per_rotation~, lower_threshold_rps~) => {
        let pulses = if pulses_per_rotation == 1 {
          "1 pulse"
        } else {
          "\{pulses_per_rotation} pulses"
        }
        "tachometer, \{pulses}/rotation, lower threshold \{lower_threshold_rps} rotations/s"
      }
    }
    let flags = signal.flags_raw.to_hex()
    let threshold = signal.threshold_raw.to_hex()
    output.append([
      "FRU image Power Supply Signals #\{i + 1} (recorded)",
      "  Predictive failure      : \{mode}",
      "  Autoswitch              : \{if signal.autoswitch_advertised() { "advertised" } else { "not advertised" }}",
      "  Power factor correction : \{if signal.power_factor_correction_advertised() { "advertised" } else { "not advertised" }}",
      "  Raw flags/threshold     : 0x\{flags} / 0x\{threshold}",
    ])
  }
  @utf8.encode(output.join("\n") + "\n")
}

///|
fn fru_management_names_text(names : Array[@ipmi.FruManagementName]) -> Bytes {
  guard !names.is_empty() else {
    return b"FRU image: no Management Access name records\n"
  }
  let lines = [
    "FRU image: Management Access names (recorded, not asset identity)",
  ]
  for i, name in names {
    let kind = match name.kind {
      StoredSystemName => "System name"
      StoredComponentName => "Component name"
    }
    let label = match name.text {
      Some(text) => Json::string(text).stringify()
      None =>
        if name.raw.is_empty() {
          "undisplayable (raw empty)"
        } else {
          let raw = [ for byte_ in name.raw => byte_.to_hex() ].join("")
          "undisplayable (raw \{raw})"
        }
    }
    lines.push("  \{i + 1}: \{kind}: \{label}")
  }
  @utf8.encode(lines.join("\n") + "\n")
}

///|
async fn run_fru_decode(path : String, view : FruImageView) -> Unit {
  let raw = read_local_capture(path, 65535L, "FRU image")
  let inventory = @ipmi.decode_fru_inventory(raw)
  let output = match view {
    InventoryFields => {
      let fields = fru_print_text(inventory, label_binary_identity=true)
      if fields.is_empty() {
        b"FRU image: no formatted chassis, board or product fields\n"
      } else {
        fields
      }
    }
    FileIds => fru_file_ids_text(inventory)
    InternalUseRaw =>
      match inventory.internal_use {
        Some(area) => area
        None => raise CliError("FRU image has no Internal Use Area")
      }
    PowerSupplies => fru_power_text("FRU image", inventory.power_supplies())
    PowerInput => fru_power_input_text(inventory.power_input_specs())
    PowerSignals => fru_power_signal_text(inventory.power_signals())
    DcRails => fru_rail_text("FRU image", inventory.power_rails())
    RailVoltage => fru_rail_voltage_text(inventory.rail_voltage_specs())
    SystemGuid => fru_system_guid_text(inventory.recorded_system_guids())
    ManagementNames =>
      fru_management_names_text(inventory.recorded_management_names())
    Compatibility =>
      fru_compatibility_text(inventory.compatibility_declarations())
  }
  @io.Writer::write(@stdio.stdout, output)
}

///|
fn fru_identity_comparison(
  label : String,
  field : @ipmi.FruIdentityFieldComparison,
) -> String {
  let show = fn(value : String?) {
    match value {
      Some(text) => Json::string(text).stringify()
      None => "unavailable"
    }
  }
  let (before, after, status) = match field {
    SameReadable(value) => (Some(value), Some(value), "unchanged")
    DifferentReadable(before~, after~) => (Some(before), Some(after), "changed")
    NotComparable(before~, after~) => (before, after, "not comparable")
  }
  "\{label}: \{show(before)} -> \{show(after)} (\{status})\n"
}

///|
async fn run_fru_compare_identity(before : String, after : String, as_json~ : Bool) -> Unit {
  let original = @ipmi.decode_fru_inventory(
    read_local_capture(before, 65535L, "before FRU image"),
  ).product_identity()
  let current = @ipmi.decode_fru_inventory(
    read_local_capture(after, 65535L, "after FRU image"),
  ).product_identity()
  let compared = original.compare(current)
  if as_json {
    @io.Writer::write(@stdio.stdout, fru_identity_diff_json(compared))
    return
  }
  @io.Writer::write(@stdio.stdout,
    fru_identity_comparison("Product Serial", compared.serial_number) +
    fru_identity_comparison("Product Asset Tag", compared.asset_tag),
  )
}

///|
fn local_inventory_id(record : @ipmi.SdrRecord) -> Byte? raise {
  if record.record_type != 0x11 {
    return None
  }
  let d = record.data
  guard d.length() >= 11 else { raise CliError("truncated FRU locator SDR") }
  // Local controller, logical FRU, LUN/bus zero, channel zero.
  if d[0] != 0x20 || d[1] == 0xff || (d[2] & 0x9f) != 0x80 || d[3] >> 4 != 0 {
    return None
  }
  let inventory_device = match (d[5], d[6]) {
    (0x10, 0 | 2) => true
    (kind, 2) => kind >= 8 && kind <= 0x0f
    _ => false
  }
  if !inventory_device {
    return None
  }
  Some(d[1])
}

///|
async fn fru_asset_inventory(
  builtin~ : Bool,
  load_records : async () -> Array[@ipmi.SdrRecord],
  read_inventory : async (Byte) -> Result[@ipmi.FruInventory, Int32],
) -> (Bytes, Int32) {
  let output = b"FRU Device Description : Builtin FRU Device (ID 0)\n".to_array()
  let append_asset = async fn(id) {
    let result = read_inventory(id) catch {
      @ipmi.ProtocolError(message) =>
        raise CliError("FRU ID \{id.to_int()}: \{message}")
      other => raise other
    }
    match result {
      Ok(inventory) => {
        fru_append(output, fru_print_text(inventory, label_binary_identity=true))
        fru_append(output, b"\n")
        0
      }
      Err(code) => {
        fru_append(
          output,
          @utf8.encode(" Device not present (\{completion_text(code)})\n\n"),
        )
        1
      }
    }
  }
  let mut status = if builtin { append_asset(0) } else { 0 }
  for record in load_records() {
    guard local_inventory_id(record) is Some(id) else { continue }
    if id == 0 {
      // The built-in entry has already been considered.
      status = 0
      continue
    }
    let data = record.data
    let name = match @ipmi.decode_sdr_latin1_name(data[10], data[11:].to_owned()) {
      Some(name) => name
      None => sdr_metadata_name(data, 10, "locator", "device")
    }
    fru_append(
      output,
      @utf8.encode("FRU Device Description : \{name} (ID \{id.to_int()})\n"),
    )
    status = append_asset(id)
  }
  (Bytes::from_array(output), status)
}

///|
async fn run_fru_print_all(client : @ipmi.Client) -> Int32 {
  let (output, status) = @async.with_timeout(10000, async fn() {
    let device = client.read(GetDeviceId).device_id()
    fru_asset_inventory(
      builtin=(device.additional_device_support & 8) != 0,
      async fn() { client.sdr_records(max_records=64) },
      async fn(id) { client.fru_inventory_result(id) },
    )
  })
  @io.Writer::write(@stdio.stdout, output)
  status
}
