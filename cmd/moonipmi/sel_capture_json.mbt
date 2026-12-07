///|
#derive(ToJson)
priv struct CaptureTimestampJson {
  raw : UInt32
  kind : String
}

///|
#derive(ToJson)
priv struct CaptureSelEventJson {
  generator_id : Int32
  revision : Int32
  sensor_type : Int32
  sensor_number : Int32
  event_type : Int32
  direction : String
  event_data_hex : String
  description : Json
  generator_source : Json?
}

///|
#derive(ToJson)
priv struct CaptureSelRecordJson {
  record_id : Int32
  record_type : Int32
  raw_hex : String
  kind : String
  timestamp : Json
  event : Json
}

///|
#derive(ToJson)
priv struct SavedSelJson {
  schema : String
  scope : String
  record_count : Int32
  records : Array[CaptureSelRecordJson]
}

///|
fn capture_sel_timestamp(stored : UInt32) -> CaptureTimestampJson {
  let kind = match @ipmi.sel_time(stored) {
    Relative(_) => "relative"
    UnixSeconds(_) => "unix_seconds"
    Unspecified => "unspecified"
  }
  { raw: stored, kind }
}

///|
fn capture_sel_generator_source_json(
  source : @ipmi.SelGeneratorSource?,
) -> Json {
  match source {
    Some(IpmbGenerator(address_7bit~, channel~, lun~)) =>
      {
        "kind": "ipmb",
        "address_7bit": address_7bit.to_int(),
        "channel": channel,
        "lun": lun,
      }
    Some(SoftwareGenerator(id~, channel~)) =>
      { "kind": "system_software", "software_id": id.to_int(), "channel": channel }
    None => Json::null()
  }
}

///|
fn capture_sel_json_row(
  record : @ipmi.SelRecord,
  with_source~ : Bool,
) -> CaptureSelRecordJson raise {
  let (kind, timestamp, event) = match record.event() {
    Some(event) => {
      let description = if event.event_type == 1 {
        event.threshold_description()
      } else {
        event.discrete_description()
      }
      let projected : CaptureSelEventJson = {
        generator_id: event.generator_id,
        revision: event.revision,
        sensor_type: event.sensor_type,
        sensor_number: event.sensor_number,
        event_type: event.event_type,
        direction: if event.deassertion { "deasserted" } else { "asserted" },
        event_data_hex: sel_raw_hex(event.event_data, 0, event.event_data.length()),
        description: capture_json_nullable(description),
        // The default schema omits this field. The source view uses null for
        // standard records whose generator cannot be decoded.
        generator_source: if with_source {
          Some(capture_sel_generator_source_json(event.generator_source()))
        } else {
          None
        },
      }
      ("standard_system_event", Some(capture_sel_timestamp(event.timestamp)), Some(projected))
    }
    None =>
      match record.oem_body() {
        Some(Timestamped(timestamp~, manufacturer_raw=_, payload=_)) =>
          ("oem_timestamped", Some(capture_sel_timestamp(timestamp)), None)
        Some(Untimed(_)) => ("oem_untimed", None, None)
        None => ("unrecognized", None, None)
      }
  }
  {
    record_id: record.record_id,
    record_type: record.record_type,
    raw_hex: sel_raw_hex(record.raw, 0, record.raw.length()),
    kind,
    timestamp: capture_json_nullable(timestamp),
    event: capture_json_nullable(event),
  }
}

///|
fn saved_sel_json(
  records : Array[@ipmi.SelRecord],
  mode : SelCaptureJsonMode,
) -> String raise {
  let with_source = mode is SelJsonWithSource
  let projected : SavedSelJson = {
    schema: if with_source {
      "moonipmi.saved-sel-source/v1"
    } else {
      "moonipmi.saved-sel/v1"
    },
    scope: "saved_inputs_origin_unverified",
    record_count: records.length(),
    records: [ for record in records => capture_sel_json_row(record, with_source~) ],
  }
  @json.ToJson::to_json(projected).stringify() + "\n"
}
