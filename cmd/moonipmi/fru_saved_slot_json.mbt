///|
#derive(ToJson)
priv struct SlotPresenceJson {
  status : String
  completion_code : Int32
  mask : Json
}

///|
#derive(ToJson)
priv struct SlotFruJson {
  status : String
  area_info_completion_code : Int32
  declared_size_bytes : Json
  word_access : Json
  product_serial : Json
  product_asset_tag : Json
}

///|
#derive(ToJson)
priv struct SlotLocatorJson {
  sdr_record_id : Int32
  name : Json
  raw_name_hex : String
}

///|
// Derived option fields are omitted by default; retain explicit nulls so a
// missing value is never confused with an older or incomplete JSON shape.
fn[T : @json.ToJson] slot_json_nullable(value : T?) -> Json {
  match value {
    Some(value) => @json.ToJson::to_json(value)
    None => Json::null()
  }
}

///|
#derive(ToJson)
priv struct SavedSlotJson {
  schema : String
  scope : String
  entity_id : Int32
  entity_instance : Int32
  sensor_number : Int32
  sensor_record_id : Int32
  local_fru_id : Int32
  locators : Array[SlotLocatorJson]
  presence : SlotPresenceJson
  fru : SlotFruJson
}

///|
fn saved_slot_presence_json(
  presence : @ipmi.SavedSlotPresence,
) -> SlotPresenceJson {
  match presence {
    PresenceReadFailed(code) =>
      {
        status: "completion_failed",
        completion_code: code.to_int(),
        mask: Json::null(),
      }
    Reported(state) => {
      let (status, mask) = match state {
        Present => ("present", None)
        Absent => ("absent", None)
        EntityDisabled => ("entity_disabled", None)
        ReadingUnavailable => ("reading_unavailable", None)
        ScanningDisabled => ("scanning_disabled", None)
        NoStatus => ("status_not_supplied", None)
        NoAssertedState => ("no_asserted_state", None)
        ConflictingStates(mask) => ("conflicting_states", Some(mask))
        UnrecognizedMask(mask) => ("unrecognized_mask", Some(mask))
      }
      { status, completion_code: 0, mask: slot_json_nullable(mask), }
    }
  }
}

///|
fn saved_slot_fru_json(fru : @ipmi.SavedSlotFru) -> SlotFruJson {
  let (status, code, info, serial, tag) = match fru {
    AreaInfoFailed(code) => ("area_info_failed", code, None, None, None)
    ImageNotSupplied(info) => ("image_not_supplied", 0, Some(info), None, None)
    ImageSupplied(info, fields) =>
      ("image_supplied", 0, Some(info), fields.serial_number, fields.asset_tag)
  }
  {
    status,
    area_info_completion_code: code.to_int(),
    declared_size_bytes: slot_json_nullable(info.map(value => value.size_bytes)),
    word_access: slot_json_nullable(info.map(value => value.word_access)),
    product_serial: slot_json_nullable(serial),
    product_asset_tag: slot_json_nullable(tag),
  }
}

///|
fn saved_slot_json(result : @ipmi.SavedSlotInventory) -> String {
  let json : SavedSlotJson = {
    schema: "moonipmi.saved-slot/v1",
    scope: "saved_inputs_origin_unverified",
    entity_id: result.sensor.entity_id,
    entity_instance: result.sensor.entity_instance,
    sensor_number: result.sensor.number.to_int(),
    sensor_record_id: result.sensor_record_id,
    local_fru_id: result.local_fru_id.to_int(),
    locators: result.locator_sources.map(fn(source) {
      {
        sdr_record_id: source.record_id,
        name: slot_json_nullable(source.locator.name),
        raw_name_hex: [
          for byte_ in source.locator.raw_name => byte_.to_hex()
        ].join(""),
      }
    }),
    presence: saved_slot_presence_json(result.presence),
    fru: saved_slot_fru_json(result.fru),
  }
  @json.ToJson::to_json(json).stringify() + "\n"
}
