///|
priv struct SelSdrSelector {
  first_number : Int32
  count : Int32
  sensor_type : Int32
  event_type : Int32
}

///|
fn sel_local_sdr_selector(record : @ipmi.SdrRecord) -> SelSdrSelector? {
  let (type_at, event_at, sharing_at) = match record.record_type {
    1 => (7, 8, None)
    2 => (7, 8, Some(18))
    3 => (5, 6, Some(7))
    _ => return None
  }
  let data = record.data
  guard data.length() > event_at && data[0] == 0x20 &&
    (data[1] & 0xf3) == 0 else { return None }
  let count = match sharing_at {
    Some(i) if data.length() > i => (data[i].to_int() & 15).max(1)
    _ => 1
  }
  Some({
    first_number: data[2].to_int(),
    count,
    sensor_type: data[type_at].to_int(),
    event_type: data[event_at].to_int(),
  })
}

///|
fn sel_sdr_names(record : @ipmi.SdrRecord, count : Int32) -> Array[String?] {
  if record.record_type == 3 {
    guard count == 1 else { return [] }
    let name = sdr_metadata_name(record.data, 11, "Event-Only", "sensor") catch {
      _ => return []
    }
    return if name.is_empty() { [] } else { [Some(name)] }
  }
  let sensors = try {
    if count > 1 {
      record.sensor_instances()
    } else if record.sensor() is Some(sensor) {
      [sensor]
    } else {
      []
    }
  } catch {
    _ => return []
  }
  sensors.map(sensor => {
    if sensor.raw_name.is_empty() { None } else { sensor.name }
  })
}

///|
fn sel_can_match_local_sdr(event : @ipmi.SelEvent) -> Bool {
  event.revision == 4 && event.generator_id == 0x20 && event.sensor_number != 0xff
}

///|
fn sel_current_sdr_label(
  event : @ipmi.SelEvent,
  sdrs : Array[@ipmi.SdrRecord],
) -> String? {
  guard sel_can_match_local_sdr(event) else { return None }
  let mut found = None
  for record in sdrs {
    guard sel_local_sdr_selector(record) is Some(selector) &&
      selector.sensor_type == event.sensor_type &&
      selector.event_type == event.event_type else { continue }
    let offset = event.sensor_number - selector.first_number
    if offset < 0 || offset >= selector.count {
      continue
    }
    guard found is None &&
      sel_sdr_names(record, selector.count).get(offset) is Some(Some(name)) else {
      return None
    }
    found = Some(name)
  }
  found
}

///|
priv struct SavedSelSdrLabel {
  sensor_type : Int32
  event_type : Int32
  name : String
}

///|
fn saved_sel_sdr_labels(
  sdrs : Array[@ipmi.SdrRecord],
) -> Map[Int32, SavedSelSdrLabel] {
  let by_number : Map[Int32, SavedSelSdrLabel?] = Map([])
  let name_counts : Map[String, Int32] = Map([])
  for record in sdrs {
    guard sel_local_sdr_selector(record) is Some(selector) else { continue }
    let names = sel_sdr_names(record, selector.count)
    for offset in 0..<selector.count {
      let number = selector.first_number + offset
      if number >= 0xff { continue }
      let candidate = match names.get(offset) {
        Some(Some(name)) => {
          name_counts[name] = name_counts.get(name).unwrap_or(0) + 1
          Some({ sensor_type: selector.sensor_type, event_type: selector.event_type, name })
        }
        _ => None
      }
      // Count declarations before selecting a label, including unnamed records
      // and records whose type differs from the historical event.
      by_number[number] = if by_number.contains(number) { None } else { candidate }
    }
  }
  let unique : Map[Int32, SavedSelSdrLabel] = Map([])
  for number, candidate in by_number {
    if candidate is Some(label) && name_counts.get(label.name) == Some(1) {
      unique[number] = label
    }
  }
  unique
}

///|
fn saved_sel_sdr_name(
  event : @ipmi.SelEvent,
  labels : Map[Int32, SavedSelSdrLabel],
) -> String? {
  guard sel_can_match_local_sdr(event) &&
    labels.get(event.sensor_number) is Some(label) &&
    label.sensor_type == event.sensor_type &&
    label.event_type == event.event_type else { return None }
  Some(label.name)
}
