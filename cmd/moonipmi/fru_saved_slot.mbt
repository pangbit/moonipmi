///|
async fn run_saved_fru_slot(
  sdr : String,
  sensor_request : String,
  sensor_reply : String,
  fru_request : String,
  fru_reply : String,
  image : String?,
  as_json~ : Bool,
) -> Unit {
  let inventory = match image {
    Some(path) => Some(read_local_capture(path, 65535L, "saved FRU image"))
    None => None
  }
  let result = @ipmi.inspect_saved_fru_slot(
    read_local_capture(sdr, 1064960L, "saved SDR capture"),
    read_local_capture(sensor_request, 3L, "saved Get Sensor Reading request"),
    read_local_capture(sensor_reply, 7L, "saved Get Sensor Reading reply"),
    read_local_capture(fru_request, 3L, "saved FRU Area Info request"),
    read_local_capture(fru_reply, 6L, "saved FRU Area Info reply"),
    image=inventory,
  )
  if as_json {
    @io.Writer::write(@stdio.stdout, saved_slot_json(result))
    return
  }
  let presence = match result.presence {
    Reported(state) => entity_presence_text(state)
    PresenceReadFailed(code) =>
      "Unknown (Get Sensor Reading completion 0x\{code.to_hex()})"
  }
  let show = fn(field : String?) {
    match field {
      Some(text) => Json::string(text).stringify()
      None => "unknown"
    }
  }
  let (fru_state, serial, asset) = match result.fru {
    AreaInfoFailed(code) =>
      ("Area Info completion 0x\{code.to_hex()}; no FRU image", None, None)
    ImageNotSupplied(info) =>
      (
        "no image supplied (Area Info declares \{info.size_bytes} bytes)",
        None,
        None,
      )
    ImageSupplied(_, identity) =>
      ("image supplied", identity.serial_number, identity.asset_tag)
  }
  let sensor = result.sensor
  let lines = [
    "Saved slot observations (not current state or verified origin)",
    "  SDR Entity: \{sensor.entity_id}.\{sensor.entity_instance}",
    "  Presence Sensor: 0x\{sensor.number.to_hex()} (SDR 0x\{sensor_hex(result.sensor_record_id, 4)})",
    "  Recorded Presence: \{presence}",
    "  Local FRU ID: 0x\{result.local_fru_id.to_hex()}",
  ]
  for source in result.locator_sources {
    let name = match source.locator.name {
      Some(text) => show(Some(text))
      None =>
        "raw 0x" +
        [ for byte_ in source.locator.raw_name => byte_.to_hex() ].join("")
    }
    lines.push(
      "  FRU Locator: \{name} (SDR 0x\{sensor_hex(source.record_id, 4)})",
    )
  }
  lines.push("  Saved FRU Evidence: \{fru_state}")
  lines.push("  Saved FRU Product Serial: \{show(serial)}")
  lines.push("  Saved FRU Product Asset Tag: \{show(asset)}")
  @io.Writer::write(@stdio.stdout, lines.join("\n") + "\n")
}
