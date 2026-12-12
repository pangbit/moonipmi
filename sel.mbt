///|
/// Raw IPMI seconds are not silently converted to a calendar date.
#derive(Eq, @debug.Debug)
pub(all) enum SelTime {
  Unspecified
  Relative(UInt32)
  UnixSeconds(UInt32)
}

///|
pub extend SelTime with Eq::{equal, not_equal}

///|
pub extend SelTime with @debug.Debug::{to_repr}

///|
pub fn sel_time(raw : UInt32) -> SelTime {
  if raw == 0xffffffffU {
    Unspecified
  } else if raw < 0x20000000U {
    Relative(raw)
  } else {
    UnixSeconds(raw)
  }
}

///|
#derive(Eq, @debug.Debug)
pub struct SelInfo {
  version : Int32
  entries : Int32
  free_space : Int32
  last_addition : UInt32
  last_erase : UInt32
  operations : Int32
}

///|
pub extend SelInfo with Eq::{equal, not_equal}

///|
pub extend SelInfo with @debug.Debug::{to_repr}

///|
/// Bit 7 reports events dropped because the SEL lacked space (§31.2).
pub fn SelInfo::overflow_reported(self : SelInfo) -> Bool {
  (self.operations & 0x80) != 0
}

///|
#derive(Eq, @debug.Debug)
pub struct SelAllocationInfo {
  alloc_units : Int32
  alloc_unit_size : Int32
  free_units : Int32
  largest_free_block : Int32
  max_record_size : Int32
}

///|
pub extend SelAllocationInfo with Eq::{equal, not_equal}

///|
pub extend SelAllocationInfo with @debug.Debug::{to_repr}

///|
pub fn Response::sel_info(self : Response) -> SelInfo raise ProtocolError {
  let d = command_data(self, "Get SEL Info")
  guard d.length() == 14 else {
    raise invalid("SEL Info must contain 14 bytes")
  }
  {
    version: d[0].to_int(),
    entries: u16(d, 1),
    free_space: u16(d, 3),
    last_addition: u32(d, 5),
    last_erase: u32(d, 9),
    operations: d[13].to_int(),
  }
}

///|
pub fn Response::sel_allocation_info(
  self : Response,
) -> SelAllocationInfo raise ProtocolError {
  let d = command_data(self, "Get SEL Allocation Info")
  guard d.length() == 9 else {
    raise invalid("SEL Allocation Info must contain 9 bytes")
  }
  {
    alloc_units: u16(d, 0),
    alloc_unit_size: u16(d, 2),
    free_units: u16(d, 4),
    largest_free_block: u16(d, 6),
    max_record_size: d[8].to_int(),
  }
}

///|
pub fn Response::sel_clock_time(self : Response) -> UInt32 raise ProtocolError {
  let data = command_data(self, "Get SEL Time")
  guard data.length() == 4 else {
    raise invalid("SEL Time must contain 4 bytes")
  }
  u32(data, 0)
}

///|
pub fn Response::sel_clock_utc_offset_minutes(
  self : Response,
) -> Int32? raise ProtocolError {
  let data = command_data(self, "Get SEL Time UTC Offset")
  guard data.length() == 2 else {
    raise invalid("Get SEL Time UTC Offset payload must contain 2 bytes")
  }
  let value = u16(data, 0)
  if value == 0x07ff {
    None
  } else {
    let offset = signed_bits(value, 16)
    guard offset >= -1440 && offset <= 1440 else {
      raise invalid("SEL time UTC offset is outside -1440..1440 minutes")
    }
    Some(offset)
  }
}

///|
/// Every 16-byte record is retained verbatim, including OEM/unknown formats.
#derive(Eq, @debug.Debug)
pub struct SelRecord {
  record_id : Int32
  record_type : Int32
  raw : Bytes
}

///|
pub extend SelRecord with Eq::{equal, not_equal}

///|
pub extend SelRecord with @debug.Debug::{to_repr}

///|
pub fn decode_sel_record(raw : Bytes) -> SelRecord raise ProtocolError {
  guard raw.length() == 16 else {
    raise invalid("SEL record must contain 16 bytes")
  }
  { record_id: u16(raw, 0), record_type: raw[2].to_int(), raw, }
}

///|
/// Read saved consecutive 16-byte SEL entries without sorting, deduplication,
/// interpretation, or a session. An empty capture is valid.
pub fn decode_sel_capture(
  raw : Bytes,
  max_records~ : Int32 = 4096,
) -> Array[SelRecord] raise ProtocolError {
  guard max_records >= 1 && max_records <= 4096 else {
    raise invalid("SEL capture limit must be in 1..4096")
  }
  guard raw.length() <= max_records * 16 else {
    raise invalid("SEL capture exceeds record limit")
  }
  guard raw.length() % 16 == 0 else {
    raise invalid("SEL capture has an incomplete 16-byte record")
  }
  let records : Array[SelRecord] = []
  for at = 0; at < raw.length(); at = at + 16 {
    records.push(decode_sel_record(slice(raw, at, at + 16)))
  }
  records
}

///|
/// Exact row comparison only, not inferred event history. Unmatched rows in
/// each capture keep their order and duplicate occurrences.
#derive(Eq, @debug.Debug)
pub struct SelCaptureDiff {
  exact_matches : Int32
  only_before : Array[SelRecord]
  only_after : Array[SelRecord]
}

///|
pub extend SelCaptureDiff with Eq::{equal, not_equal}

///|
pub extend SelCaptureDiff with @debug.Debug::{to_repr}

///|
/// Match equal 16-byte rows one-for-one between two saved captures, regardless
/// of their order. IDs, timestamps and decoded event labels are not join keys.
pub fn compare_sel_captures(
  before : Bytes,
  after : Bytes,
  max_records~ : Int32 = 4096,
) -> SelCaptureDiff raise ProtocolError {
  let old = decode_sel_capture(before, max_records~)
  let current = decode_sel_capture(after, max_records~)
  let only_before = unpaired_capture_rows(old, current, row => row.raw)
  let only_after = unpaired_capture_rows(current, old, row => row.raw)
  { exact_matches: old.length() - only_before.length(), only_before, only_after }
}

///|
#derive(Eq, @debug.Debug)
pub struct SelEvent {
  timestamp : UInt32
  generator_id : Int32
  revision : Int32
  sensor_type : Int32
  sensor_number : Int32
  event_type : Int32
  deassertion : Bool
  event_data : Bytes
}

///|
pub extend SelEvent with Eq::{equal, not_equal}

///|
pub extend SelEvent with @debug.Debug::{to_repr}

///|
/// The two ID namespaces recorded by a standard SEL generator field.
#derive(Eq, @debug.Debug)
pub(all) enum SelGeneratorSource {
  IpmbGenerator(address_7bit~ : Byte, channel~ : Int32, lun~ : Int32)
  SoftwareGenerator(id~ : Byte, channel~ : Int32)
}

///|
pub extend SelGeneratorSource with Eq::{equal, not_equal}

///|
pub extend SelGeneratorSource with @debug.Debug::{to_repr}

///|
/// Decode the recorded generator of a revision-4 SEL event (E7 Table 32-1).
/// Channel identifies the recorded ingress; zero can have several origins.
pub fn SelEvent::generator_source(self : SelEvent) -> SelGeneratorSource? {
  guard self.revision == 4 && (self.generator_id & 0x0c00) == 0 else {
    return None
  }
  let software = (self.generator_id & 1) != 0
  let id = ((self.generator_id >> 1) & 0x7f).to_byte()
  let channel = self.generator_id >> 12
  let lun = (self.generator_id >> 8) & 3
  guard !software || lun == 0 else { return None }
  Some(
    if software {
      SoftwareGenerator(id~, channel~)
    } else {
      IpmbGenerator(address_7bit=id, channel~, lun~)
    },
  )
}

///|
/// Decode only standard system-event records (type 0x02).
pub fn SelRecord::event(self : SelRecord) -> SelEvent? raise ProtocolError {
  guard self.raw.length() == 16 else {
    raise invalid("SEL record must contain 16 bytes")
  }
  if self.record_type != 2 {
    return None
  }
  let d = self.raw
  Some({
    timestamp: u32(d, 3),
    generator_id: u16(d, 7),
    revision: d[9].to_int(),
    sensor_type: d[10].to_int(),
    sensor_number: d[11].to_int(),
    event_type: d[12].to_int() & 127,
    deassertion: (d[12].to_int() & 128) != 0,
    event_data: slice(d, 13, 16),
  })
}

///|
/// The standard header layouts for OEM records (§32.2 and §32.3).
/// The OEM payload is never interpreted, and untimed rows have no manufacturer.
#derive(Eq, @debug.Debug)
pub(all) enum SelOemBody {
  Timestamped(timestamp~ : UInt32, manufacturer_raw~ : Int32, payload~ : Bytes)
  Untimed(Bytes)
}

///|
pub extend SelOemBody with Eq::{equal, not_equal}

///|
pub extend SelOemBody with @debug.Debug::{to_repr}

///|
pub fn SelRecord::oem_body(self : SelRecord) -> SelOemBody? raise ProtocolError {
  guard self.raw.length() == 16 else {
    raise invalid("SEL record must contain 16 bytes")
  }
  let raw = self.raw
  if self.record_type >= 0xc0 && self.record_type <= 0xdf {
    Some(
      Timestamped(
        timestamp=u32(raw, 3),
        manufacturer_raw=u16(raw, 7) | (raw[9].to_int() << 16),
        payload=slice(raw, 10, 16),
      ),
    )
  } else if self.record_type >= 0xe0 && self.record_type <= 0xff {
    Some(Untimed(slice(raw, 3, 16)))
  } else {
    None
  }
}

///|
/// Threshold event direction describes the recorded transition, not live health.
/// OEM/sensor-specific events and unknown event revisions are not interpreted.
pub fn SelEvent::threshold_description(self : SelEvent) -> String? {
  if self.revision != 4 || self.event_type != 1 || self.event_data.length() != 3 {
    return None
  }
  threshold_event_description(self.event_data[0].to_int() & 15)
}

///|
/// Raw values saved in a threshold event, independent of today's SDR or sensor.
#derive(Eq, @debug.Debug)
pub struct SelThresholdSamples {
  trigger_reading : Byte
  trigger_threshold : Byte?
}

///|
pub extend SelThresholdSamples with Eq::{equal, not_equal}

///|
pub extend SelThresholdSamples with @debug.Debug::{to_repr}

///|
/// Decode only values explicitly marked as a reading or threshold in a defined
/// revision-4 threshold event. Unknown auxiliary bytes remain in event_data.
pub fn SelEvent::threshold_samples(self : SelEvent) -> SelThresholdSamples? {
  guard self.threshold_description() is Some(_) else { return None }
  let flags = self.event_data[0]
  // This sample view requires an explicitly tagged trigger reading.
  guard (flags & 0xc0) == 0x40 else { return None }
  Some({
    trigger_reading: self.event_data[1],
    trigger_threshold: if (flags & 0x30) == 0x10 {
      Some(self.event_data[2])
    } else {
      None
    },
  })
}

///|
fn threshold_event_description(offset : Int32) -> String? {
  match offset {
    0 => Some("Lower Non-critical going low")
    1 => Some("Lower Non-critical going high")
    2 => Some("Lower Critical going low")
    3 => Some("Lower Critical going high")
    4 => Some("Lower Non-recoverable going low")
    5 => Some("Lower Non-recoverable going high")
    6 => Some("Upper Non-critical going low")
    7 => Some("Upper Non-critical going high")
    8 => Some("Upper Critical going low")
    9 => Some("Upper Critical going high")
    10 => Some("Upper Non-recoverable going low")
    11 => Some("Upper Non-recoverable going high")
    _ => None
  }
}

///|
// IPMI v2.0 rev. 1.1 Table 42-2, generic discrete types 0x02-0x0c.
// These labels describe the recorded state, not the overall device health.
let generic_discrete_labels : Array[Array[String]] = [
  ["Usage: idle", "Usage: active", "Usage: busy"],
  ["State: clear", "State: active"],
  ["Failure prediction: clear", "Failure prediction: active"],
  ["Below or at limit", "Above limit"],
  ["Meets performance target", "Below performance target"],
  [
    "Severity: normal", "Severity: normal to noncritical", "Severity: rose to critical",
    "Severity: rose to unrecoverable", "Severity: fell to noncritical",
    "Severity: unrecoverable to critical", "Severity: unrecoverable", "Severity: monitor",
    "Severity: informational",
  ],
  ["Device Absent", "Device Present"],
  ["Device Disabled", "Device Enabled"],
  [
    "Operation: running", "Operation: testing", "Operation: powered off", "Operation: online",
    "Operation: offline", "Operation: not on duty", "Operation: degraded",
    "Operation: saving power", "Operation: installation error",
  ],
  [
    "Redundancy: full", "Redundancy: lost", "Redundancy: partial",
    "No redundancy: sufficient resources after loss", "No redundancy: minimum resources restored",
    "No redundancy: insufficient resources", "Redundancy: degraded from fully redundant",
    "Redundancy: degraded from non-redundant",
  ],
  ["ACPI D0", "ACPI D1", "ACPI D2", "ACPI D3"],
]

///|
fn generic_discrete_description(event_type : Int32, offset : Int32) -> String? {
  guard event_type >= 2 && event_type <= 0x0c else { return None }
  let names = generic_discrete_labels[event_type - 2]
  if offset >= 0 && offset < names.length() {
    Some(names[offset])
  } else {
    None
  }
}

///|
/// Optional context carried by a historical generic discrete event.
/// These are recorded labels, not a present device status.
#derive(Eq, @debug.Debug)
pub struct SelGenericEventContext {
  severity : String?
  previous_state : String?
}

///|
pub extend SelGenericEventContext with Eq::{equal, not_equal}

///|
pub extend SelGenericEventContext with @debug.Debug::{to_repr}

///|
/// Read context only from a standard, defined generic discrete event with an
/// explicitly tagged previous state/severity byte. Reserved and OEM codes stay raw.
pub fn SelEvent::generic_context(self : SelEvent) -> SelGenericEventContext? {
  guard self.revision == 4 && self.event_data.length() == 3 else { return None }
  let first = self.event_data[0].to_int()
  guard (first & 0xc0) == 0x40 &&
    generic_discrete_description(self.event_type, first & 15) is Some(_) else {
    return None
  }
  // IPMI v2.0 rev. 1.1 section 29.7: the upper nibble is a Severity offset;
  // the lower one is an offset in the event's own generic state table.
  let context = self.event_data[1].to_int()
  let severity = generic_discrete_description(7, context >> 4)
  let previous_state = generic_discrete_description(self.event_type, context & 15)
  if severity is None && previous_state is None {
    None
  } else {
    Some({ severity, previous_state, })
  }
}

///|
fn entity_presence_description(offset : Int32) -> String? {
  match offset {
    0 => Some("Present")
    1 => Some("Absent")
    2 => Some("Disabled")
    _ => None
  }
}

///|
fn sel_power_supply_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 Table 42-3, type 0x08. The input can be AC or DC.
  match offset {
    0 => Some("PSU presence detected")
    1 => Some("PSU failure detected")
    2 => Some("PSU failure predicted")
    3 => Some("PSU input lost")
    4 => Some("PSU input lost or out of range")
    5 => Some("PSU input present but out of range")
    6 => Some("PSU configuration error")
    7 => Some("PSU standby (inactive)")
    _ => None
  }
}

///|
fn memory_state_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 Sensor Type Codes, type 0x0C.
  match offset {
    0 => Some("Correctable memory error (ECC or other)")
    1 => Some("Uncorrectable memory error (ECC or other)")
    2 => Some("Memory parity error")
    3 => Some("Memory scrub failed (stuck bit)")
    4 => Some("Memory device disabled")
    5 => Some("Correctable memory error logging limit reached")
    6 => Some("Memory presence detected")
    7 => Some("Memory configuration error")
    8 => Some("Spare memory")
    9 => Some("Memory automatically throttled")
    10 => Some("Memory critical overtemperature")
    _ => None
  }
}

///|
fn power_unit_state_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 Sensor Type Codes, system Power Unit (0x09).
  match offset {
    0 => Some("Power unit powered off or down")
    1 => Some("Power unit cycled")
    2 => Some("Power unit 240 VA power-down")
    3 => Some("Power unit interlock power-down")
    4 => Some("Power unit input lost")
    5 => Some("Power unit soft-power control failure")
    6 => Some("Power unit failure detected")
    7 => Some("Power unit failure predicted")
    _ => None
  }
}

///|
fn drive_slot_state_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 type 0x0D. Keep the established short display labels.
  match offset {
    0 => Some("Drive Present")
    1 => Some("Drive Fault")
    2 => Some("Predictive Failure")
    3 => Some("Hot Spare")
    4 => Some("Parity Check In Progress")
    5 => Some("In Critical Array")
    6 => Some("In Failed Array")
    7 => Some("Rebuild In Progress")
    8 => Some("Rebuild Aborted")
    _ => None
  }
}

///|
fn processor_state_description(offset : Int32) -> String? {
  // IPMI v2.0 rev. 1.1 type 0x07. Keep existing SDR labels.
  match offset {
    0 => Some("IERR")
    1 => Some("Thermal Trip")
    2 => Some("FRB1/BIST failure")
    3 => Some("FRB2/Hang in POST failure")
    4 => Some("FRB3/Processor startup/init failure")
    5 => Some("Configuration Error")
    6 => Some("SM BIOS Uncorrectable CPU-complex Error")
    7 => Some("Presence detected")
    8 => Some("Disabled")
    9 => Some("Terminator presence detected")
    10 => Some("Throttled")
    11 => Some("Uncorrectable machine check exception")
    12 => Some("Correctable machine check error")
    _ => None
  }
}

///|
/// Shared base names for standard sensor-specific states. Each reader checks
/// its own source eligibility first. Historical and sampled PSU wording differ.
fn sensor_specific_description(sensor_type : Int32, offset : Int32) -> String? {
  match sensor_type {
    0x05 => {
      let names = [
        "General Chassis intrusion", "Drive Bay intrusion", "I/O Card area intrusion",
        "Processor area intrusion", "System unplugged from LAN", "Unauthorized dock",
        "FAN area intrusion",
      ]
      names.get(offset)
    }
    0x07 => processor_state_description(offset)
    0x08 => sel_power_supply_description(offset)
    0x09 => power_unit_state_description(offset)
    0x0c => memory_state_description(offset)
    0x0d => drive_slot_state_description(offset)
    0x0f => firmware_state_description(offset)
    0x10 => log_status_description(offset)
    0x12 => system_event_description(offset)
    0x13 | 0x14 | 0x1b | 0x24 | 0x27 | 0x29 =>
      platform_state_description(sensor_type, offset)
    0x19 => ["Chipset did not respond to a power-state request", "Chipset thermal trip"].get(offset)
    0x1d | 0x1e | 0x1f | 0x20 => boot_event_description(sensor_type, offset)
    0x21 => slot_event_description(offset)
    0x22 => system_acpi_state_description(offset)
    0x23 => watchdog2_event_description(offset)
    0x25 => entity_presence_description(offset)
    0x28 => management_health_description(offset)
    0x2b => version_change_description(offset)
    0x2c => fru_state_description(offset)
    _ => None
  }
}

///|
/// Describe standard generic discrete states and selected sensor-specific events.
/// Direction and any optional Event Data 2/3 are separate from the base state.
pub fn SelEvent::discrete_description(self : SelEvent) -> String? {
  if self.revision != 4 || self.event_data.length() != 3 {
    return None
  }
  let offset = self.event_data[0].to_int() & 15
  if self.event_type != 0x6f {
    return generic_discrete_description(self.event_type, offset)
  }
  match self.sensor_type {
    0x06 => recorded_platform_security_description(offset)
    0x11 => legacy_watchdog_event_description(offset)
    0x2a => self.session_audit_kind().map(kind => kind.label())
    _ => sensor_specific_description(self.sensor_type, offset)
  }
}

///|
/// Standard qualifiers of a recorded Power Supply configuration event.
#derive(Eq, @debug.Debug)
pub(all) enum SelPsuConfigurationIssue {
  VendorMismatch
  RevisionMismatch
  AssociatedProcessorMissing
  CapacityMismatch
  VoltageMismatch
}

///|
pub extend SelPsuConfigurationIssue with Eq::{equal, not_equal}

///|
pub extend SelPsuConfigurationIssue with @debug.Debug::{to_repr}

///|
/// Return a qualifier only when Event Data 3 is explicitly sensor-specific and
/// contains a defined value. Unspecified, reserved and OEM data stay raw.
pub fn SelEvent::psu_configuration_issue(
  self : SelEvent,
) -> SelPsuConfigurationIssue? {
  guard self.revision == 4 &&
    self.sensor_type == 8 &&
    self.event_type == 0x6f &&
    self.event_data.length() == 3 else {
    return None
  }
  // IPMI v2.0 rev. 1.1 §29.7 and Table 42-3, type 0x08 offset 0x06.
  guard (self.event_data[0] & 0x3f) == 0x36 else { return None }
  match self.event_data[2] {
    0 => Some(VendorMismatch)
    1 => Some(RevisionMismatch)
    2 => Some(AssociatedProcessorMissing)
    3 => Some(CapacityMismatch)
    4 => Some(VoltageMismatch)
    _ => None
  }
}

///|
pub async fn Client::sel_info(self : Client) -> SelInfo {
  self.exchange(0x0a, 0x40, b"").sel_info()
}

///|
/// Read allocation metadata only when the caller selects this read-only command.
pub async fn Client::sel_allocation_info(self : Client) -> SelAllocationInfo {
  self.exchange(0x0a, 0x41, b"").sel_allocation_info()
}

///|
/// Read the raw 32-bit timestamp from the SEL clock.
pub async fn Client::sel_clock_time(self : Client) -> UInt32 {
  self.exchange(0x0a, 0x48, b"").sel_clock_time()
}

///|
/// Read the controller's current optional offset (§31.11a).
/// Do not use this value to convert historical SEL entries.
pub async fn Client::sel_clock_utc_offset_minutes(self : Client) -> Int32? {
  self.exchange(0x0a, 0x5c, b"").sel_clock_utc_offset_minutes()
}

///|
async fn Client::sel_entry_data(self : Client, id : Int32) -> Bytes {
  let data = command_data(
    self.exchange(
      0x0a,
      0x43,
      Bytes::from_array([0, 0, byte(id), byte(id >> 8), 0, 0xff]),
    ),
    "Get SEL Entry",
  )
  guard data.length() == 18 else {
    raise invalid("Get SEL Entry must return a complete record")
  }
  data
}

///|
/// Read exactly one concrete record ID, not the first/last sentinel values.
/// The returned raw bytes do not imply a current SDR or FRU association.
pub async fn Client::sel_record(self : Client, id : Int32) -> SelRecord {
  guard id >= 1 && id < 0xffff else {
    raise invalid("expected a concrete SEL record ID in 1..65534")
  }
  let data = self.sel_entry_data(id)
  let record = decode_sel_record(slice(data, 2, 18))
  guard record.record_id == id else {
    raise invalid("SEL record identity mismatch")
  }
  record
}

///|
/// Whole-record reads need no reservation. Reject cycles, identity/count changes,
/// and changed repository timestamps. This is not an atomic snapshot: mutations
/// that preserve count/timestamps can escape detection. No clear/delete/repair.
pub async fn Client::sel_records(
  self : Client,
  max_records~ : Int32 = 256,
  timeout_ms~ : Int32 = 10000,
) -> Array[SelRecord] {
  self.sel_first_records(0, max_records~, timeout_ms~)
}

///|
/// Read up to count entries in repository order. Zero requests the whole log.
/// max_records still bounds the advertised size. The final repository metadata
/// check also applies to prefixes, but unread entries are not validated.
pub async fn Client::sel_first_records(
  self : Client,
  count : Int32,
  max_records~ : Int32 = 256,
  timeout_ms~ : Int32 = 10000,
) -> Array[SelRecord] {
  guard count >= 0 else { raise invalid("SEL first count must be nonnegative") }
  guard max_records >= 1 && max_records <= 4096 else {
    raise invalid("SEL record limit must be in 1..4096")
  }
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    let info = self.sel_info()
    guard info.entries <= max_records else {
      raise invalid("SEL repository exceeds record limit")
    }
    let records : Array[SelRecord] = []
    if info.entries == 0 {
      return records
    }
    let wanted = if count == 0 { info.entries } else { count.min(info.entries) }
    let seen : Map[Int32, Bool] = Map([])
    let mut id = 0
    while records.length() < wanted {
      guard records.is_empty() || id != 0 else {
        raise invalid("invalid next SEL record ID")
      }
      guard id != 0xffff else {
        raise invalid("SEL chain ended before advertised record count")
      }
      let data = self.sel_entry_data(id)
      let record = decode_sel_record(slice(data, 2, 18))
      guard record.record_id != 0 &&
        record.record_id != 0xffff &&
        (id == 0 || record.record_id == id) &&
        !seen.contains(record.record_id) else {
        raise invalid("SEL record identity mismatch or repeated record")
      }
      seen[record.record_id] = true
      records.push(record)
      id = u16(data, 0)
    }
    if wanted == info.entries {
      guard id == 0xffff else {
        raise invalid("SEL record count changed or chain is cyclic")
      }
    } else {
      guard id != 0 && id != 0xffff && !seen.contains(id) else {
        raise invalid("invalid next SEL record after selected prefix")
      }
    }
    let after = self.sel_info()
    guard after.entries == info.entries &&
      after.last_addition == info.last_addition &&
      after.last_erase == info.last_erase else {
      raise invalid("SEL repository changed during read")
    }
    records
  })
}
