///|
/// One listed entity instance or an inclusive range from a type 0x08 record.
/// Instance bytes retain the recorded logical-entity bit.
#derive(Eq, @debug.Debug)
pub struct SdrEntityMember {
  entity_id : Byte
  first_instance : Byte
  last_instance : Byte?
}

///|
pub extend SdrEntityMember with Eq::{equal, not_equal}

///|
pub extend SdrEntityMember with @debug.Debug::{to_repr}

///|
/// Stored system-relative association metadata (§43.4). Flags and links are
/// reported, not used to infer presence or merge records.
#derive(Eq, @debug.Debug)
pub struct SdrEntityAssociation {
  container_id : Byte
  container_instance : Byte
  linked : Bool
  presence_sensor_required : Bool
  members : Array[SdrEntityMember]
}

///|
pub extend SdrEntityAssociation with Eq::{equal, not_equal}

///|
pub extend SdrEntityAssociation with @debug.Debug::{to_repr}

///|
fn system_sdr_instance(value : Byte) -> Bool {
  (value & 0x7f) < 0x60
}

///|
pub fn SdrRecord::system_entity_association(
  self : SdrRecord,
) -> SdrEntityAssociation? raise ProtocolError {
  guard self.record_type == 0x08 else { return None }
  let data = self.data
  guard data.length() == 11 else {
    raise invalid("system SDR entity association body must contain 11 bytes")
  }
  guard data[0] != 0 && system_sdr_instance(data[1]) else {
    raise invalid("invalid SDR system-relative container")
  }
  let flags = data[2]
  let members : Array[SdrEntityMember] = []
  if (flags & 0x80) == 0 {
    for at = 3; at < 11; at = at + 2 {
      let entity_id = data[at]
      let instance = data[at + 1]
      if entity_id == 0 {
        guard at != 3 && instance == 0 else {
          raise invalid("incomplete SDR entity association member")
        }
      } else {
        guard system_sdr_instance(instance) else {
          raise invalid("device-relative instance in a system SDR entity association")
        }
        members.push({ entity_id, first_instance: instance, last_instance: None })
      }
    }
  } else {
    for at in [3, 7] {
      let entity_id = data[at]
      let first = data[at + 1]
      let last_id = data[at + 2]
      let last = data[at + 3]
      if at == 7 && entity_id == 0 && first == 0 && last_id == 0 && last == 0 {
        continue
      }
      guard entity_id != 0 &&
        last_id == entity_id &&
        (first & 0x80) == (last & 0x80) &&
        system_sdr_instance(first) &&
        system_sdr_instance(last) &&
        first <= last else {
        raise invalid("invalid SDR entity association range")
      }
      members.push({ entity_id, first_instance: first, last_instance: Some(last) })
    }
  }
  Some({
    container_id: data[0],
    container_instance: data[1],
    linked: (flags & 0x40) != 0,
    presence_sensor_required: (flags & 0x20) != 0,
    members,
  })
}

///|
/// One stored address-qualified entity. The full address/channel bytes are
/// retained, not normalized into an address that the client can follow.
#derive(Eq, @debug.Debug)
pub struct SdrAddressedEntity {
  entity_id : Byte
  instance : Byte
  address_byte : Byte
  channel_byte : Byte
}

///|
pub extend SdrAddressedEntity with Eq::{equal, not_equal}

///|
pub extend SdrAddressedEntity with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct SdrAddressedMember {
  first : SdrAddressedEntity
  last : SdrAddressedEntity?
}

///|
pub extend SdrAddressedMember with Eq::{equal, not_equal}

///|
pub extend SdrAddressedMember with @debug.Debug::{to_repr}

///|
/// Type 0x09 recorded endpoints (§43.5), without resolving relationships.
#derive(Eq, @debug.Debug)
pub struct SdrAddressedEntityAssociation {
  container : SdrAddressedEntity
  linked : Bool
  presence_sensor_required : Bool
  members : Array[SdrAddressedMember]
  reserved_tail : Bytes
}

///|
pub extend SdrAddressedEntityAssociation with Eq::{equal, not_equal}

///|
pub extend SdrAddressedEntityAssociation with @debug.Debug::{to_repr}

///|
fn stored_addressed_member(
  data : Bytes,
  offset : Int32,
) -> SdrAddressedEntity? raise ProtocolError {
  let address_byte = data[offset]
  let channel_byte = data[offset + 1]
  let entity_id = data[offset + 2]
  let instance = data[offset + 3]
  if entity_id == 0 {
    guard address_byte == 0 && channel_byte == 0 && instance == 0 else {
      raise invalid("incomplete SDR device-relative association member")
    }
    None
  } else {
    Some({ entity_id, instance, address_byte, channel_byte })
  }
}

///|
pub fn SdrRecord::addressed_entity_association(
  self : SdrRecord,
) -> SdrAddressedEntityAssociation? raise ProtocolError {
  guard self.record_type == 0x09 else { return None }
  let data = self.data
  guard data.length() == 27 else {
    raise invalid("device-relative SDR entity association body must contain 27 bytes")
  }
  guard data[0] != 0 else { raise invalid("missing SDR device-relative container") }
  let container : SdrAddressedEntity = {
    entity_id: data[0],
    instance: data[1],
    address_byte: data[2],
    channel_byte: data[3],
  }
  let flags = data[4]
  let members : Array[SdrAddressedMember] = []
  if (flags & 0x80) == 0 {
    for offset in [5, 9, 13, 17] {
      match stored_addressed_member(data, offset) {
        Some(first) => members.push({ first, last: None })
        None if offset == 5 => raise invalid("missing first SDR device-relative member")
        None => ()
      }
    }
  } else {
    for offset in [5, 13] {
      let first = stored_addressed_member(data, offset)
      let last = stored_addressed_member(data, offset + 4)
      match (first, last) {
        (Some(first), Some(last)) if first.entity_id == last.entity_id =>
          members.push({ first, last: Some(last) })
        (None, None) if offset == 13 => ()
        _ => raise invalid("incomplete or mismatched SDR device-relative range")
      }
    }
  }
  Some({
    container,
    linked: (flags & 0x40) != 0,
    presence_sensor_required: (flags & 0x20) != 0,
    members,
    reserved_tail: slice(data, 21, data.length()),
  })
}
