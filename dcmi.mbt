///|
#derive(Eq, @debug.Debug)
pub struct DcmiCapabilities {
  selector : Int32
  conformance : Int32
  revision : Int32
  raw : Bytes
}

///|
pub extend DcmiCapabilities with Eq::{equal, not_equal}

///|
pub extend DcmiCapabilities with @debug.Debug::{to_repr}

///|
pub fn Response::dcmi_capabilities(
  self : Response,
  selector : Int32,
) -> DcmiCapabilities raise ProtocolError {
  guard self.completion_code == 0 else {
    raise invalid(
      "Get DCMI Capabilities failed (completion code \{self.completion_code})",
    )
  }
  let d = self.data
  let required = if selector == 5 { 16 } else { 8 }
  guard d.length() == required && d[0] == 0xdc else {
    raise invalid("DCMI capabilities response layout is invalid")
  }
  let conformance = u16(d, 1)
  guard conformance == 1 || conformance == 0x0101 || conformance == 0x0501 else {
    raise invalid("unsupported DCMI conformance")
  }
  guard d[3] == 1 || d[3] == 2 else {
    raise invalid("unsupported DCMI capabilities revision")
  }
  { selector, conformance, revision: d[3].to_int(), raw: d, }
}

///|
pub async fn Client::dcmi_capabilities(
  self : Client,
  selector : Int32,
) -> DcmiCapabilities {
  guard selector >= 1 && selector <= 5 else {
    raise invalid("DCMI capability selector must be in 1..5")
  }
  self
  .exchange(0x2c, 1, Bytes::from_array([0xdc, selector.to_byte()]))
  .dcmi_capabilities(selector)
}

///|
/// Platform asset tag bytes and the DCMI Get Asset Tag completion code. Codes
/// 80h–83h describe FRU encodings and accompany the corresponding stored data.
#derive(Eq, @debug.Debug)
pub struct DcmiAssetTag {
  raw : Bytes
  completion_code : Int32
}

///|
pub extend DcmiAssetTag with Eq::{equal, not_equal}

///|
pub extend DcmiAssetTag with @debug.Debug::{to_repr}

///|
fn Response::dcmi_asset_tag_length(
  self : Response,
  count : Int32,
) -> Int32 raise ProtocolError {
  let code = self.completion_code
  guard code == 0 || (code >= 0x80 && code <= 0x83) else {
    raise invalid("Get DCMI Asset Tag failed (completion code \{code})")
  }
  let data = self.data
  guard data.length() == 2 + count && data[0] == 0xdc && data[1] <= 63 else {
    raise invalid("DCMI asset tag response layout is invalid")
  }
  data[1].to_int()
}

///|
/// Read the platform's DCMI asset tag (DCMI 1.5 §6.4.2). A length-only request
/// precedes at most four 16-byte chunks. Return only a complete tag and retain
/// the encoding completion code, including on FRU-backed implementations.
pub async fn Client::dcmi_asset_tag(self : Client) -> DcmiAssetTag {
  errdefer self.abort()
  @async.with_timeout(10000, async fn() {
    let header = self.exchange(0x2c, 0x06, b"\xdc\x00\x00")
    let total = header.dcmi_asset_tag_length(0)
    let raw = Buffer(capacity=total)
    for offset = 0; offset < total; offset = offset + 16 {
      let count = (total - offset).min(16)
      let page = self.exchange(
        0x2c,
        0x06,
        Bytes::from_array([0xdc, offset.to_byte(), count.to_byte()]),
      )
      let length = page.dcmi_asset_tag_length(count)
      guard length == total && page.completion_code == header.completion_code else {
        raise invalid("DCMI asset tag changed during read")
      }
      raw.write_bytesview(page.data[2:])
    }
    { raw: raw.contents(), completion_code: header.completion_code, }
  })
}

///|
fn Response::dcmi_controller_id_page(
  self : Response,
  count : Int32,
) -> (Int32, BytesView) raise ProtocolError {
  let data = command_data(
    self, "Get DCMI Management Controller Identifier String",
  )
  guard data.length() >= 2 && data[0] == 0xdc && data[1] <= 63 else {
    raise invalid("DCMI controller identifier response layout is invalid")
  }
  let length = data[1].to_int()
  let chunk = data[2:]
  if length == 0 && (chunk.is_empty() || (chunk.length() == 1 && chunk[0] == 0)) {
    return (0, chunk[:0])
  }
  guard count <= length &&
    chunk.length() == count &&
    chunk.iter().all(b => b != 0) else {
    raise invalid("DCMI controller identifier response layout is invalid")
  }
  (length, chunk)
}

///|
/// Read the controller name used by DCMI for DHCP Option 12 (§6.4.6.1).
/// The result contains the reported non-NUL bytes, including an empty result
/// when the reported length is zero. No name or address is synthesized.
pub async fn Client::dcmi_controller_id(self : Client) -> Bytes {
  errdefer self.abort()
  @async.with_timeout(10000, async fn() {
    let (total, first) = self
      .exchange(0x2c, 0x09, b"\xdc\x00\x01")
      .dcmi_controller_id_page(1)
    let raw = Buffer(capacity=total)
    for offset = 0; offset < total; offset = offset + 16 {
      let count = (total - offset).min(16)
      let (length, chunk) = self
        .exchange(
          0x2c,
          0x09,
          Bytes::from_array([0xdc, offset.to_byte(), count.to_byte()]),
        )
        .dcmi_controller_id_page(count)
      guard length == total && (offset != 0 || chunk[0] == first[0]) else {
        raise invalid("DCMI controller identifier changed during read")
      }
      raw.write_bytesview(chunk)
    }
    raw.contents()
  })
}

///|
/// Reported system input power statistics for DCMI mode 01h (§6.6.1).
/// Watt fields represent a measurement only when measurement_active() is true.
#derive(Eq, @debug.Debug)
pub struct DcmiPowerReading {
  current_watts : Int32
  minimum_watts : Int32
  maximum_watts : Int32
  average_watts : Int32
  timestamp_raw : UInt32
  sampling_period_ms : UInt32
  state_raw : Byte
}

///|
pub extend DcmiPowerReading with Eq::{equal, not_equal}

///|
pub extend DcmiPowerReading with @debug.Debug::{to_repr}

///|
pub fn DcmiPowerReading::measurement_active(self : DcmiPowerReading) -> Bool {
  (self.state_raw & 0x40) != 0
}

///|
let dcmi_system_power_request : Bytes = b"\xdc\x01\x00\x00"

///|
fn Response::dcmi_system_power(
  self : Response,
) -> DcmiPowerReading raise ProtocolError {
  let data = command_data(self, "Get DCMI Power Reading")
  guard data.length() == 18 && data[0] == 0xdc else {
    raise invalid("DCMI power reading response layout is invalid")
  }
  {
    current_watts: u16(data, 1),
    minimum_watts: u16(data, 3),
    maximum_watts: u16(data, 5),
    average_watts: u16(data, 7),
    timestamp_raw: u32(data, 9),
    sampling_period_ms: u32(data, 13),
    state_raw: data[17],
  }
}

///|
/// Read mode-01 system power statistics from the current direct peer.
pub async fn Client::dcmi_power_reading(self : Client) -> DcmiPowerReading {
  self.exchange(0x2c, 0x02, dcmi_system_power_request).dcmi_system_power()
}

///|
/// Decode a saved direct LUN-0 mode-01 request and reply. The request supplies
/// the mode because mode 02h uses a different unit for the sampling period.
pub fn decode_saved_dcmi_power_reading(
  request : Bytes,
  reply : Bytes,
) -> DcmiPowerReading raise ProtocolError {
  guard request == b"\xb0\x02" + dcmi_system_power_request else {
    raise invalid(
      "expected a saved direct mode-01 Get DCMI Power Reading request",
    )
  }
  guard reply.length() >= 3 &&
    reply.length() <= 21 &&
    reply[0] == 0xb4 &&
    reply[1] == 2 else {
    raise invalid("expected a saved direct Get DCMI Power Reading reply")
  }
  let response : Response = {
    completion_code: reply[2].to_int(),
    data: slice(reply, 3, reply.length()),
  }
  response.dcmi_system_power()
}

///|
#derive(Eq, @debug.Debug)
pub struct DcmiTemperatureReading {
  entity : Int32
  instance : Int32
  negative : Bool
  magnitude : Int32
}

///|
pub extend DcmiTemperatureReading with Eq::{equal, not_equal}

///|
pub extend DcmiTemperatureReading with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct DcmiTemperaturePage {
  total_instances : Int32
  readings : Array[DcmiTemperatureReading]
  raw : Bytes
}

///|
pub extend DcmiTemperaturePage with Eq::{equal, not_equal}

///|
pub extend DcmiTemperaturePage with @debug.Debug::{to_repr}

///|
pub fn Response::dcmi_temperatures(
  self : Response,
  entity : Int32,
  entity_instance : Int32,
) -> DcmiTemperaturePage raise ProtocolError {
  guard self.completion_code == 0 else {
    raise invalid(
      "Get DCMI Temperature Readings failed (completion code \{self.completion_code})",
    )
  }
  let d = self.data
  guard d.length() >= 3 && (d.length() - 3) % 2 == 0 && d[0] == 0xdc else {
    raise invalid("DCMI temperature response layout is invalid")
  }
  let total = d[1].to_int()
  let count = d[2].to_int()
  guard count <= 8 && d.length() == 3 + count * 2 else {
    raise invalid("DCMI temperature response count is inconsistent")
  }
  guard entity_instance >= 0 &&
    entity_instance <= total &&
    count <= total - entity_instance else {
    raise invalid("DCMI temperature instance range is inconsistent")
  }
  let readings = []
  for index in 0..<count {
    let at = 3 + index * 2
    let raw = d[at].to_int()
    readings.push({
      entity,
      instance: d[at + 1].to_int(),
      negative: (raw & 128) != 0,
      magnitude: raw & 127,
    })
  }
  { total_instances: total, readings, raw: d, }
}

///|
pub async fn Client::dcmi_temperatures_response(
  self : Client,
  entity : Int32,
  entity_instance~ : Int32 = 0,
) -> Response {
  guard entity >= 0x40 && entity <= 0x42 else {
    raise invalid("DCMI temperature entity must be inlet, CPU or baseboard")
  }
  guard entity_instance >= 0 && entity_instance <= 255 else {
    raise invalid("DCMI temperature entity instance must be in 0..255")
  }
  self.exchange(
    0x2c,
    0x10,
    Bytes::from_array([0xdc, 1, entity.to_byte(), entity_instance.to_byte(), 0]),
  )
}

///|
pub async fn Client::dcmi_temperatures(
  self : Client,
  entity : Int32,
  entity_instance~ : Int32 = 0,
) -> DcmiTemperaturePage {
  self
  .dcmi_temperatures_response(entity, entity_instance~)
  .dcmi_temperatures(entity, entity_instance)
}

///|
#derive(Eq, @debug.Debug)
pub struct DcmiEntityCompletion {
  entity : Int32
  completion_code : Int32
}

///|
pub extend DcmiEntityCompletion with Eq::{equal, not_equal}

///|
pub extend DcmiEntityCompletion with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct DcmiTemperatureReport {
  readings : Array[DcmiTemperatureReading]
  skipped_entities : Array[DcmiEntityCompletion]
}

///|
pub extend DcmiTemperatureReport with Eq::{equal, not_equal}

///|
pub extend DcmiTemperatureReport with @debug.Debug::{to_repr}

///|
pub async fn Client::dcmi_temperature_report(
  self : Client,
) -> DcmiTemperatureReport {
  errdefer self.abort()
  @async.with_timeout(10000, async fn() {
    let results = []
    let skipped_entities = []
    for entity in [0x40, 0x41, 0x42] {
      let response = self.dcmi_temperatures_response(entity)
      if response.completion_code != 0 {
        skipped_entities.push({
          entity,
          completion_code: response.completion_code,
        })
        continue
      }
      let first = response.dcmi_temperatures(entity, 0)
      if first.total_instances == 0 {
        continue
      }
      let mut offset = 0
      let mut remaining = first.total_instances
      while remaining > 0 {
        let count = if remaining < 8 { remaining } else { 8 }
        let response = self.dcmi_temperatures_response(
          entity,
          entity_instance=offset,
        )
        if response.completion_code != 0 {
          raise invalid(
            "DCMI temperature page failed (completion code \{response.completion_code})",
          )
        }
        let page = response.dcmi_temperatures(entity, offset)
        guard page.total_instances == first.total_instances else {
          raise invalid("DCMI temperature instance count changed during read")
        }
        results.append(page.readings)
        offset += count
        remaining -= count
      }
    }
    { readings: results, skipped_entities, }
  })
}

///|
pub async fn Client::dcmi_temperature_readings(
  self : Client,
) -> Array[DcmiTemperatureReading] {
  self.dcmi_temperature_report().readings
}
