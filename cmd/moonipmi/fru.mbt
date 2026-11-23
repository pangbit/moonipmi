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
fn fru_print_text(inventory : @ipmi.FruInventory) -> Bytes raise {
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
    fru_area_fields(
      output,
      area,
      [
        "Product Manufacturer", "Product Name", "Product Part Number", "Product Version",
        "Product Serial", "Product Asset Tag",
      ],
      "Product Extra",
      7,
    )
  }
  Bytes::from_array(output)
}

///|
async fn run_fru_print(client : @ipmi.Client, argument : String) -> Int32 {
  if argument == "help" {
    @stdio.stderr.write("fru print [fru id] - print information about FRU(s)\n")
    return 0
  }
  let parsed = Ok(number(argument, 0, 255)) catch { error => Err(error) }
  guard parsed is Ok(device_id) else {
    @stdio.stderr.write(
      "FRU ID '\{argument}' is either invalid or out of range.\n",
    )
    return 1
  }
  let inventory = client.fru_inventory(device_id.to_byte())
  @stdio.stdout.write(fru_print_text(inventory))
  0
}
