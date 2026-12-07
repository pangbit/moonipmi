///|
/// A successful presence reading and a command failure are distinct. Neither
/// a completion code nor an unclassified reading says the slot is empty.
#derive(Eq, @debug.Debug)
pub(all) enum SavedSlotPresence {
  Reported(EntityPresence)
  PresenceReadFailed(Byte)
}

///|
pub extend SavedSlotPresence with Eq::{equal, not_equal}

///|
pub extend SavedSlotPresence with @debug.Debug::{to_repr}

///|
/// Independent FRU evidence: a failed Area Info query, a size declaration
/// without an image, or the readable Product Area fields of a supplied
/// image. None establishes actual presence or verifies origin.
#derive(Eq, @debug.Debug)
pub(all) enum SavedSlotFru {
  AreaInfoFailed(Byte)
  ImageNotSupplied(FruInfo)
  ImageSupplied(FruInfo, FruProductIdentity)
}

///|
pub extend SavedSlotFru with Eq::{equal, not_equal}

///|
pub extend SavedSlotFru with @debug.Debug::{to_repr}

///|
/// Matching local metadata for one explicitly selected slot in one supplied
/// snapshot. File association is the caller's responsibility; no SEL, device,
/// clock or previous slot identity is consulted.
#derive(Eq, @debug.Debug)
pub struct SavedSlotInventory {
  sensor_record_id : Int32
  sensor : SdrSensor
  local_fru_id : Byte
  locator_sources : Array[SdrLocalFruLocatorSource]
  presence : SavedSlotPresence
  fru : SavedSlotFru
}

///|
pub extend SavedSlotInventory with Eq::{equal, not_equal}

///|
pub extend SavedSlotInventory with @debug.Debug::{to_repr}

///|
/// Inspect already saved direct LUN-0 Get Sensor Reading and Get FRU
/// Inventory Area Info exchanges. The requests select the sensor and FRU;
/// the sensor number must belong to one Full/Compact declaration, including
/// the members of a shared Compact SDR. A matching SDR entity corroborates
/// stored metadata. Capture provenance and physical identity remain the
/// caller's responsibility.
pub fn inspect_saved_fru_slot(
  sdr : Bytes,
  presence_request : Bytes,
  presence_reply : Bytes,
  fru_request : Bytes,
  fru_reply : Bytes,
  image~ : Bytes? = None,
) -> SavedSlotInventory raise ProtocolError {
  let number = saved_sensor_reading_number(presence_request)
  let records = decode_sdr_capture(sdr)
  let mut selected : (SdrRecord, SdrSensor, Int32)? = None
  for record in records {
    guard record.saved_reading_sensor() is Some(sensor) &&
      sensor.owner_id == 0x20 && sensor.owner_channel == 0 &&
      sensor.owner_lun == 0 else { continue }
    let offset = number.to_int() - sensor.number.to_int()
    guard offset >= 0 && offset < sensor.sharing_count.max(1) else { continue }
    guard selected is None else {
      raise invalid("multiple direct SDRs match the saved presence sensor")
    }
    selected = Some((record, sensor, offset))
  }
  guard selected is Some((record, base, offset)) else {
    raise invalid("no direct Full/Compact SDR matches the saved presence sensor")
  }
  let sensor_record_id = record.record_id
  let sensor = if base.sharing_count > 1 {
    record.sensor_instances()[offset]
  } else {
    base
  }
  guard !sensor.logical_entity && supports_entity_presence(sensor) else {
    raise invalid("selected SDR does not describe presence for a physical entity")
  }
  let response = saved_sensor_reading_response(presence_reply)
  let presence : SavedSlotPresence = if response.completion_code == 0 {
    let reading = saved_sensor_reading_from_response(sensor_record_id, sensor, response)
    guard sensor.entity_presence(reading.reading) is Some(state) else {
      raise invalid("saved reading has no interpretable presence layout")
    }
    Reported(state)
  } else {
    guard response.data.is_empty() else {
      raise invalid("failed saved Get Sensor Reading reply has unexpected data")
    }
    PresenceReadFailed(response.completion_code.to_byte())
  }
  guard fru_request.length() == 3 && fru_request[0] == 0x28 &&
    fru_request[1] == 0x10 else {
    raise invalid("expected a saved direct LUN-0 Get FRU Inventory Area Info request")
  }
  let local_fru_id = fru_request[2]
  check_fru_device_id(local_fru_id)
  let locator_sources = []
  for locators in group_local_fru_locators(records[:]) {
    if locators.id != local_fru_id { continue }
    for source in locators.sources {
      let locator = source.locator
      if locator.logical_entity { continue }
      guard locator.entity_id == sensor.entity_id &&
        locator.entity_instance == sensor.entity_instance else {
        raise invalid("saved local FRU locators disagree with the selected physical entity")
      }
      locator_sources.push(source)
    }
  }
  guard !locator_sources.is_empty() else {
    raise invalid("no saved direct local FRU locator matches the selected physical entity")
  }
  guard fru_reply.length() >= 3 && fru_reply.length() <= 6 &&
    fru_reply[0] == 0x2c && fru_reply[1] == 0x10 else {
    raise invalid("invalid saved Get FRU Inventory Area Info reply")
  }
  let fru : SavedSlotFru = if fru_reply[2] != 0 {
    guard fru_reply.length() == 3 && image is None else {
      raise invalid("failed saved FRU Area Info reply has unexpected data or image")
    }
    AreaInfoFailed(fru_reply[2])
  } else {
    let info = Response::{
      completion_code: 0,
      data: slice(fru_reply, 3, fru_reply.length()),
    }.fru_info()
    guard info.size_bytes >= 8 && (!info.word_access || info.size_bytes % 2 == 0) else {
      raise invalid("invalid declared size or alignment for saved FRU inventory")
    }
    match image {
      None => ImageNotSupplied(info)
      Some(data) => {
        guard data.length() == info.size_bytes else {
          raise invalid("stored FRU image size differs from the saved declaration")
        }
        ImageSupplied(info, decode_fru_inventory(data).product_identity())
      }
    }
  }
  { sensor_record_id, sensor, local_fru_id, locator_sources, presence, fru }
}
