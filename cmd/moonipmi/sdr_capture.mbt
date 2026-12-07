///|
async fn run_sdr_bcd_name(path : String) -> Unit {
  let record = @ipmi.decode_sdr_record(read_local_capture(path, 260L, "saved SDR"))
  guard record.stored_bcd_plus_name() is Some(name) else {
    raise CliError("expected a saved SDR with a BCD Plus identifier")
  }
  @io.Writer::write(@stdio.stdout, name + "\n")
}

///|
fn sdr_capture_name(record : @ipmi.SdrRecord) -> String? {
  try {
    match record.record_type {
      1 | 2 => {
        guard record.sensor() is Some(sensor) else { return None }
        let id_at = if record.record_type == 1 { 42 } else { 26 }
        sdr_capture_id_text(record.data[id_at], sensor.raw_name, sensor.name)
      }
      _ => None
    }
  } catch {
    _ => None
  }
}

///|
fn sdr_capture_id_text(code : Byte, raw : Bytes, existing : String?) -> String? {
  if existing is Some(_) {
    existing
  } else {
    @ipmi.decode_sdr_latin1_name(code, raw)
  }
}

///|
fn sdr_stored_entity(entity_id : Byte, instance : Byte) -> String {
  let suffix = if (instance & 0x80) != 0 { " (logical)" } else { "" }
  "\{entity_id.to_int()}.\{instance.to_int() & 0x7f}\{suffix}"
}

///|
fn sdr_association_lines(
  association : @ipmi.SdrEntityAssociation,
) -> Array[String] {
  let container = sdr_stored_entity(
    association.container_id,
    association.container_instance,
  )
  let lines = [
    "SDR Group Container : \{container}\n",
    "Record Link Flag    : \{association.linked}\n",
    "Presence Policy Flag: \{association.presence_sensor_required}\n",
  ]
  for item in association.members {
    let first = sdr_stored_entity(item.entity_id, item.first_instance)
    match item.last_instance {
      None => lines.push("Stored Member      : \{first}\n")
      Some(last) => {
        let end = sdr_stored_entity(item.entity_id, last)
        lines.push("Stored Range       : \{first} .. \{end}\n")
      }
    }
  }
  lines
}

///|
fn sdr_stored_addressed_entity(entity : @ipmi.SdrAddressedEntity) -> String {
  sdr_stored_entity(entity.entity_id, entity.instance) +
  " [address-byte=0x\{entity.address_byte.to_hex()}, channel-byte=0x\{entity.channel_byte.to_hex()}]"
}

///|
fn sdr_addressed_association_lines(
  association : @ipmi.SdrAddressedEntityAssociation,
) -> Array[String] {
  let container = sdr_stored_addressed_entity(association.container)
  let lines = [
    "SDR Addressed Container : \{container}\n",
    "Addressed Link Flag    : \{association.linked}\n",
    "Addressed Presence Policy Flag: \{association.presence_sensor_required}\n",
  ]
  for item in association.members {
    let first = sdr_stored_addressed_entity(item.first)
    match item.last {
      None => lines.push("Stored Addressed Member: \{first}\n")
      Some(last) => {
        let end = sdr_stored_addressed_entity(last)
        lines.push("Stored Addressed Range : \{first} .. \{end}\n")
      }
    }
  }
  lines
}

///|
fn sdr_mc_locator_lines(locator : @ipmi.SdrMcLocator) -> Array[String] {
  let channel = (locator.channel_byte & 0x0f).to_int()
  let entity = match locator.entity_id {
    Some(id) => sdr_stored_entity(id, locator.entity_instance)
    None => "unspecified"
  }
  let capability_names = locator.capability_names()
  let capabilities = if capability_names.is_empty() {
    "none declared"
  } else {
    capability_names.join(", ")
  }
  let lines = [
    "MC Locator Address Byte: 0x\{locator.address_byte.to_hex()}\n",
    "MC Locator Channel     : \{channel} (raw 0x\{locator.channel_byte.to_hex()})\n",
    "MC Locator Entity      : \{entity}\n",
    "MC Power/Init Flags    : 0x\{locator.power_and_initialization_flags.to_hex()}\n",
    "MC Declared Capabilities: \{capabilities}\n",
  ]
  if sdr_capture_id_text(locator.id_type_length, locator.raw_name, locator.name)
    is Some(name) {
    lines.push("Stored Name      : \{name}\n")
  }
  lines
}

///|
fn sdr_generic_locator_lines(
  locator : @ipmi.SdrGenericLocator,
) -> Array[String] {
  let entity = match locator.entity_id {
    Some(id) => sdr_stored_entity(id, locator.entity_instance)
    None => "unspecified"
  }
  let lines = [
    "Generic Access Address Byte: 0x\{locator.access_address_byte.to_hex()}\n",
    "Generic Device 7-bit Address: 0x\{locator.slave_address_7bit().to_hex()} (raw 0x\{locator.device_address_byte.to_hex()})\n",
    "Generic Channel          : \{locator.channel()}\n",
    "Generic Access LUN       : \{locator.access_lun()}\n",
    "Generic Private Bus Field: \{locator.private_bus_field()}\n",
    "Generic Extra Addresses  : \{locator.additional_addresses()}\n",
    "Generic Entity           : \{entity}\n",
    "Generic Type/Modifier    : 0x\{locator.device_type.to_hex()}/0x\{locator.device_modifier.to_hex()}\n",
  ]
  if sdr_capture_id_text(locator.id_type_length, locator.raw_name, locator.name)
    is Some(name) {
    lines.push("Stored Name      : \{name}\n")
  }
  lines
}

///|
fn sdr_event_only_lines(sensor : @ipmi.SdrEventOnlySensor) -> Array[String] {
  let owner = match sensor.owner {
    IpmbAddress(id) => "IPMB 7-bit address 0x\{id.to_hex()}"
    SoftwareId(id) => "system software ID 0x\{id.to_hex()}"
  }
  let entity = sdr_stored_entity(sensor.entity_id, sensor.entity_instance)
  let lines = [
    "Event-Only Sensor Number: 0x\{sensor.number.to_hex()}\n",
    "Event-Only Owner        : \{owner} (raw 0x\{sensor.owner_byte.to_hex()})\n",
    "Event-Only Channel/LUNs : \{sensor.channel()} / \{sensor.sensor_lun()} / \{sensor.fru_owner_lun()} (channel/sensor/FRU)\n",
    "Event-Only Entity       : \{entity}\n",
    "Event-Only Type Codes   : 0x\{sensor.sensor_type.to_hex()}/0x\{sensor.event_type.to_hex()}\n",
    "Event-Only Share Field  : \{sensor.share_count_field()} (raw 0x\{sensor.share_and_direction.to_hex()}/0x\{sensor.share_modifier.to_hex()})\n",
  ]
  if sdr_capture_id_text(sensor.id_type_length, sensor.raw_name, sensor.name)
    is Some(name) {
    lines.push("Stored Name      : \{name}\n")
  }
  lines
}

///|
fn sdr_mc_confirmation_lines(
  identity : @ipmi.SdrMcConfirmation,
) -> Array[String] {
  let device = match identity.device_id {
    Some(id) => "0x" + id.to_hex()
    None => "unspecified"
  }
  let manufacturer = match identity.manufacturer_id {
    Some(id) => "0x" + sensor_hex(id, 5)
    None => "ignore for comparison"
  }
  let product = match identity.product_id {
    ProductId(id) => "0x" + sensor_hex(id, 4)
    Unspecified => "unspecified"
    IgnoreForComparison => "ignore for comparison"
  }
  let major = (identity.ipmi_version_bcd & 15).to_int()
  let minor = (identity.ipmi_version_bcd >> 4).to_int()
  let version = if identity.ipmi_version_bcd == 0 || major > 9 || minor > 9 {
    "unrecognized (raw 0x" + identity.ipmi_version_bcd.to_hex() + ")"
  } else {
    "\{major}.\{minor}"
  }
  let m = identity.firmware_minor_bcd
  let firmware = if m >> 4 > 9 || (m & 15) > 9 {
    "\{identity.firmware_major} / minor BCD unrecognized (raw 0x\{m.to_hex()})"
  } else {
    "\{identity.firmware_major}.\{m.to_hex()}"
  }
  let guid = match identity.raw_guid {
    Some(raw) => [ for byte in raw => byte.to_hex() ].join("")
    None => "unspecified"
  }
  [
    "MC Confirmation Address Byte: 0x\{identity.address_byte.to_hex()}\n",
    "MC Confirmation Channel     : \{identity.channel}\n",
    "MC Confirmation Device ID    : \{device}\n",
    "MC Confirmation Revision     : \{identity.device_revision}\n",
    "MC Confirmation Firmware     : \{firmware}\n",
    "MC Confirmation IPMI Version : \{version}\n",
    "MC Confirmation Manufacturer : \{manufacturer}\n",
    "MC Confirmation Product      : \{product}\n",
    "MC Confirmation GUID (raw)    : \{guid}\n",
  ]
}

///|
fn sdr_capture_bytes(records : Array[@ipmi.SdrRecord], csv : Bool) -> Bytes {
  let output : Array[String] = []
  for i, record in records {
    let id = "0x" + sensor_hex(record.record_id, 4)
    let kind = "0x" + sensor_hex(record.record_type, 2)
    let body = [ for byte in record.data => byte.to_hex() ].join("")
    if csv {
      output.push("\{id},\{kind},\{body}\n")
    } else {
      if i > 0 {
        output.push("\n")
      }
      output.push("SDR Record ID    : \{id}\n")
      output.push("Record Type      : \{kind}\n")
      output.push("Raw Payload      : \{body}\n")
      if sdr_capture_name(record) is Some(name) {
        output.push("Stored Name      : \{name}\n")
      } else if record.stored_packed_ascii_name() is Some(name) {
        output.push("Stored Name      : \{name}\n")
      }
      let locator = record.fru_locator() catch { _ => None }
      if locator is Some(locator) {
        if sdr_capture_id_text(
            locator.id_type_length,
            locator.raw_name,
            locator.name,
          )
          is Some(name) {
          output.push("Stored Name      : \{name}\n")
        }
        output.push(
          "FRU Entity       : \{locator.entity_id}.\{locator.entity_instance}\n",
        )
        if locator.local_standard_id() is Some(id) {
          output.push("Local FRU ID     : 0x\{id.to_hex()}\n")
        }
      }
      let association = record.system_entity_association() catch { _ => None }
      if association is Some(association) {
        output.append(sdr_association_lines(association))
      }
      let addressed = record.addressed_entity_association() catch { _ => None }
      if addressed is Some(addressed) {
        output.append(sdr_addressed_association_lines(addressed))
      }
      let mc_locator = record.mc_locator() catch { _ => None }
      if mc_locator is Some(locator) {
        output.append(sdr_mc_locator_lines(locator))
      }
      let generic_locator = record.generic_locator() catch { _ => None }
      if generic_locator is Some(locator) {
        output.append(sdr_generic_locator_lines(locator))
      }
      let event_only = record.event_only_sensor() catch { _ => None }
      if event_only is Some(sensor) {
        output.append(sdr_event_only_lines(sensor))
      }
      let confirmation = record.mc_confirmation() catch { _ => None }
      if confirmation is Some(identity) {
        output.append(sdr_mc_confirmation_lines(identity))
      }
      let oem = record.oem_envelope() catch { _ => None }
      if oem is Some(envelope) {
        let raw = [
          for value in envelope.manufacturer_raw => value.to_hex()
        ].join("")
        let vendor = match envelope.manufacturer {
          ReportedOemManufacturer(id) => "0x" + sensor_hex(id, 5)
          UnspecifiedOemManufacturer => "unspecified"
          UnrecognizedOemManufacturer => "unrecognized"
        }
        output.push("OEM Manufacturer : \{vendor} (raw \{raw})\n")
        output.push(
          "OEM Payload Bytes: \{envelope.vendor_payload.length()} (opaque)\n",
        )
      }
    }
  }
  @utf8.encode(output.join(""))
}

///|
async fn run_sdr_readraw(path : String, csv : Bool) -> Unit {
  let capture = read_local_capture(path, 1064960L, "SDR capture")
  let records = @ipmi.decode_sdr_capture(capture)
  if records.is_empty() {
    @io.Writer::write(@stdio.stderr, "SDR capture is empty\n")
    return
  }
  @io.Writer::write(@stdio.stdout, sdr_capture_bytes(records, csv))
}

///|
async fn run_sdr_dump(client : @ipmi.Client, path : String) -> Int32 {
  let capture = @async.with_timeout(10000, async fn() {
    let records = client.sdr_records()
    @ipmi.encode_sdr_capture(records[:])
  })
  // Write beside the destination so the completed file can be renamed without
  // replacing an existing capture, even when two exports target the same name.
  let directory = match path.rev_find("/") {
    Some(separator) => path[:separator + 1].to_owned()
    None => ""
  }
  let suffix = @crypto.random(12).to_array().map(b => b.to_hex()).join("")
  let temporary = directory + ".moonipmi-sdr-" + suffix
  try {
    let file = @fs.create(temporary, allow_existing=false, permission=0o600)
    errdefer (@fs.remove(temporary) catch { _ => () })
    {
      defer file.close()
      @io.Writer::write(file, capture)
      file.sync(only_data=true)
    }
    @fs.rename(temporary, path, replace=false)
  } catch {
    @os_error.OSError(_) as error => {
      let reason = if error.is_EEXIST() {
        "output already exists"
      } else {
        Show::to_string(error)
      }
      @io.Writer::write(
        @stdio.stderr,
        "moonipmi: cannot save SDR capture '\{path}': \{reason}\n",
      )
      return 1
    }
    error => raise error
  }
  @io.Writer::write(
    @stdio.stdout,
    "Dumping Sensor Data Repository to '\{path}'\n",
  )
  0
}

///|
async fn run_sdr_compare_captures(before : String, after : String, as_json~ : Bool) -> Unit {
  let old = read_local_capture(before, 1064960L, "before SDR capture")
  let current = read_local_capture(after, 1064960L, "after SDR capture")
  let diff = @ipmi.compare_sdr_captures(old, current)
  if as_json {
    let row = fn(value : @ipmi.SdrRecord) {
      capture_diff_json_row(value.record_id, value.record_type, value.captured_bytes())
    }
    @io.Writer::write(@stdio.stdout, capture_diff_json(
      "sdr", diff.exact_matches, diff.only_before.map(row), diff.only_after.map(row),
    ))
    return
  }
  let output = ["Exact matching rows: \{diff.exact_matches}\n"]
  for
    (side, records) in [
      ("before", diff.only_before),
      ("after", diff.only_after),
    ] {
    output.push("Only in \{side} capture: \{records.length()}\n")
    for row in records {
      let id = sensor_hex(row.record_id, 4)
      let kind = sensor_hex(row.record_type, 2)
      let raw = [ for value in row.captured_bytes() => value.to_hex() ].join("")
      output.push("  0x\{id} 0x\{kind} \{raw}\n")
    }
  }
  @io.Writer::write(@stdio.stdout, output.join(""))
}
