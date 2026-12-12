///|
suberror CliError {
  CliError(String)
}

///|
struct Options {
  host : String
  port : Int32
  username : String
  exchange_timeout_ms : Int32
  channel : Int32?
  csv : Bool
}

///|
priv enum SelCaptureJsonMode {
  SelJsonV1
  SelJsonWithSource
}

///|
enum Invocation {
  Help
  Version
  ReadSelCapture(String, csv~ : Bool, json~ : SelCaptureJsonMode?)
  ReadExtendedSelCapture(String, String?)
  CompareSavedFirmware(String, String, as_json~ : Bool)
  ReadSavedChassisStatus(String, full~ : Bool)
  ReadSavedRestartCause(String)
  ReadSavedPohCounter(String)
  CompareSavedPohCounters(String, String, same_device_in_order~ : Bool)
  ReadSavedSelInfo(String)
  ReadSavedSelTime(String, String)
  ReadSavedSelAllocation(String)
  ReadSavedSdrAllocation(String)
  ReadSavedSelEntry(String, String, raw~ : Bool)
  ReadSavedSelChain(Array[(String, String)], raw~ : Bool)
  CompareSavedSelCount(String, Array[(String, String)])
  CompareSelCaptures(String, String, as_json~ : Bool)
  ReadSdrCapture(String, csv~ : Bool)
  ReadSdrBcdName(String)
  ReadSdrCompactSharing(String)
  ReadSdrCalibration(String)
  ReadSdrThresholdMetadata(String)
  ReadSavedSensorReading(String, String, String)
  ReadSavedSensorThresholds(String, String, String)
  ReadStoredSensorHysteresis(String)
  ReadSavedSensorHysteresis(String, String, String)
  ReadSavedSensorType(String, String, String)
  ReadSavedSensorEventEnables(String, String, String)
  ReadSavedSensorEventStatus(String, String, String)
  ReadSavedSensorReadingWithFactors(String, String, String, String, String)
  ReadDeviceSdrFragments(String)
  ReadDeviceSdrChain(Array[String])
  ReadSavedDeviceSdrInfo(String, String)
  CompareDeviceSdrInfo(String, String, String, String)
  CompareDeviceSdrCount(String, String, Array[String])
  ReadRepositorySdrFragments(String, raw~ : Bool)
  ReadRepositorySdrChain(Array[String], raw~ : Bool)
  ReadSavedRepositoryInfo(String)
  ReadSavedRepositoryTime(String)
  CompareRepositorySdrCount(String, Array[String])
  ReadLegacySdrChannel(String)
  CompareSdrCaptures(String, String, as_json~ : Bool)
  ReadFruImage(String, FruImageView)
  ReadSavedFruAreaInfo(String)
  CompareFruImageLength(String, String)
  ReadSavedFruCapture(String, raw~ : Bool)
  CompareFruIdentity(String, String, as_json~ : Bool)
  InspectSavedFruSlot(String, String, String, String, String, String?, as_json~ : Bool)
  ReadHostCapabilities(@ipmi.HostInterfaceKind, String)
  ReadHostInterfaceStatus(@ipmi.HostInterfaceKind, String)
  ReadSavedSelfTest(String, String)
  ReadSavedSsifSdr(String, String)
  ReadHostSpmi(String)
  ReadHostSmbiosIpmi(String)
  CompareSavedHostDeclarations(String, String)
  ReadHostDeviceId(@ipmi.HostInterfaceKind, String, String)
  ReadHostMessageFlags(String)
  ReadHostEventBuffer(String)
  Read(Options, ReadCommand)
}

///|
priv enum FruImageView {
  InventoryFields
  FileIds
  InternalUseRaw
  PowerSupplies
  PowerInput
  PowerSignals
  DcRails
  RailVoltage
  SystemGuid
  ManagementNames
  Compatibility
}

///|
priv enum SdrFilter {
  All
  Sensors
  Full
  Compact
}

///|
priv enum SdrMetadataFilter {
  EventOnly(extended~ : Bool)
  FruLocators
  McLocators
  GenericLocators
}

///|
priv enum SelSelection {
  All
  First(Int32)
  Last(Int32)
}

///|
enum ReadCommand {
  LanPrint
  Lan6Print(Lan6Field, Int32)
  Lan6RouterPolicy(Int32)
  Lan6RouterSlots(Int32)
  Lan6RouterPrefixStatus(Int32, Byte)
  Lan6RouterHopLimit(Int32)
  Statistics
  Alerts(Int32?)
  Enables
  DeviceGuid(String)
  ControllerGuid
  SystemInfo(String)
  DeviceInfo
  Watchdog
  ReportedAcpiPowerState
  SelfTest(chassis~ : Bool)
  ChassisStatus(power_only~ : Bool)
  ChassisCapabilities
  PowerControl(String)
  PowerOnHours
  Identify(String)
  SdrInfo
  SdrAllocation
  SdrTimeGet
  SdrDeviceInfo(@ipmi.DeviceSdrCount)
  SdrDeviceRecord(Int32)
  SdrDeviceDump(String)
  SdrRepositoryHeader(Int32)
  SdrType(String?)
  SdrEntity(SdrEntitySelector)
  SdrGet(String)
  SdrDump(String)
  SdrHysteresis(String)
  SdrEventEnables(String)
  SdrEventStatus(String)
  SdrReportedType(String)
  SdrFactors(String, Byte)
  SdrDynamicValue(String)
  SdrDynamicThresholds(String)
  SdrThresholds(String)
  SdrMetadataList(SdrMetadataFilter)
  SdrList(SdrFilter)
  SdrExtendedList(SdrFilter)
  SensorList
  SensorReading(Array[String])
  SensorGet(String)
  FruPrint(String)
  FruPrintAll
  FruRead(Byte, String)
  FruAreaInfo(Byte)
  FruRetryBusy(Byte)
  FruPower(Byte)
  FruRails(Byte)
  SelInfo
  SelList(SelSelection, extended~ : Bool)
  SelGet(Int32)
  SelWriteRaw(String)
  SelTimeGet
  SelTimeUtcOffset
  SelAuxiliaryInfo(@ipmi.SelAuxiliaryLog)
  SelEventReceiver
  UserSummary(Int32)
  UserList(Int32)
  ChannelGetAccess(Int32, Int32?)
  ChannelInfo(Int32)
  ChannelPayloadSupport(Int32)
  ChannelPayloadVersion(Int32, @ipmi.StandardPayload)
  SolStatus
  SolConfiguration(Int32, SolConfigField)
  ChannelGetCiphers(@ipmi.CipherPayload, Int32)
  ChannelAuthCapabilities(Int32, Int32)
  DcmiDiscover
  DcmiAssetTag
  DcmiControllerId
  DcmiPowerReading
  DcmiPowerLimit
  DcmiGetTempReading
  SessionActive
  SessionAll
  SessionId(UInt32)
  SessionHandle(UInt32)
  PowerPolicies
  RestartCause
  BootParameter(Byte, Byte)
}

///|
// The reference uses C strtol/strtoul with base zero, not MoonBit literals.
fn number(text : StringView, minimum : Int32, maximum : Int32) -> Int32 raise {
  let text = text.trim_start(chars=" \t\n\r\u{b}\u{c}")
  let negative = text.has_prefix("-")
  let text = if negative || text.has_prefix("+") { text[1:] } else { text }
  let (base, digits) = if text.has_prefix("0x") || text.has_prefix("0X") {
    (16U, text[2:])
  } else if text.has_prefix("0") {
    (8U, text)
  } else {
    (10U, text)
  }
  // Validate before parse_int: it also accepts underscores and another prefix.
  guard !digits.is_empty() && digits.all(c => c.is_digit(base)) else {
    raise CliError("invalid numeric argument")
  }
  let magnitude = @string.parse_int(digits, radix=base.reinterpret_as_int()) catch {
    _ => raise CliError("invalid numeric argument")
  }
  let value = if negative { -magnitude } else { magnitude }
  guard value >= minimum && value <= maximum else {
    raise CliError("numeric argument out of supported range")
  }
  value
}

///|
fn payload_channel_selector(text : String) -> Int32 raise {
  let channel = number(text, 0, 15)
  guard channel != 12 && channel != 13 else {
    raise CliError("payload channel must be 0..11, 14 or 15")
  }
  channel
}

///|
fn sdr_diagnostic_command(command : ArrayView[String]) -> ReadCommand? raise {
  match command {
    ["sdr", verb, name] if !name.is_empty() =>
      match verb {
        "get" => Some(SdrGet(name))
        "dump" => Some(SdrDump(name))
        "device-dump" => Some(SdrDeviceDump(name))
        "hysteresis" => Some(SdrHysteresis(name))
        "event-enables" => Some(SdrEventEnables(name))
        "event-status" => Some(SdrEventStatus(name))
        "sensor-type" => Some(SdrReportedType(name))
        "dynamic-value" => Some(SdrDynamicValue(name))
        "dynamic-thresholds" => Some(SdrDynamicThresholds(name))
        "thresholds" => Some(SdrThresholds(name))
        _ => None
      }
    ["sdr", "factors", name, raw] if !name.is_empty() =>
      Some(SdrFactors(name, number(raw, 0, 255).to_byte()))
    _ => None
  }
}

///|
fn saved_sel_pair_paths(paths : ArrayView[String]) -> Array[(String, String)] raise CliError {
  guard paths.length() % 2 == 0 && paths.length() / 2 <= 4096 &&
    paths.all(path => !path.is_empty()) else {
    raise CliError("expected 1..4096 saved SEL request/reply pairs")
  }
  [ for i in 0..<(paths.length() / 2) => (paths[2 * i], paths[2 * i + 1]) ]
}

///|
fn two_capture_paths(
  command : ArrayView[String],
  name : String,
) -> (String, String, Bool) raise CliError {
  let as_json = command.length() > 2 && command[2] == "--json"
  let start = if as_json { 3 } else { 2 }
  guard command.length() == start + 2 &&
    !command[start].is_empty() && !command[start + 1].is_empty() else {
    raise CliError("expected \{name} [--json] <before-file> <after-file>")
  }
  (command[start], command[start + 1], as_json)
}

///|
// This is the supported short-option subset, not a replacement for getopt.
fn invocation(args : Array[String]) -> Invocation raise {
  let mut host = ""
  let mut username = ""
  let mut port = 623
  let mut exchange_timeout_ms = 2000
  let mut environment_password = false
  let mut remote_options = false
  let mut csv = false
  let mut index = 0
  while index < args.length() && args[index].has_prefix("-") {
    let token = args[index]
    index += 1
    if token == "--" {
      break
    }
    guard token.length() > 1 else { raise CliError("unsupported option") }
    let mut cursor = 1
    while cursor < token.length() {
      let flag = token[cursor:cursor + 1]
      cursor += 1
      match flag {
        "h" => return Help
        "V" => return Version
        "c" => csv = true
        "E" => {
          remote_options = true
          environment_password = true
        }
        "H" | "p" | "U" | "I" | "C" | "L" | "N" | "R" => {
          remote_options = true
          let value = if cursor < token.length() {
            token[cursor:].to_owned()
          } else {
            guard index < args.length() else {
              raise CliError("option requires an argument")
            }
            let value = args[index]
            index += 1
            value
          }
          cursor = token.length()
          match flag {
            "H" => host = value
            "p" => port = number(value, 1, 65535)
            "U" => username = value
            "I" => {
              guard value == "lanplus" else {
                raise CliError("only -I lanplus is supported")
              }
            }
            "C" => {
              guard number(value, 0, 255) == 17 else {
                raise CliError("only -C 17 is supported")
              }
            }
            "L" => {
              guard value == "USER" || value == "USER+" else {
                raise CliError("only User privilege is supported")
              }
            }
            "N" => exchange_timeout_ms = number(value, 1, 60) * 1000
            _ => {
              guard number(value, 0, 2147483647) == 1 else {
                raise CliError("only one attempt (-R 1) is supported")
              }
            }
          }
        }
        _ => raise CliError("unsupported option; see -h")
      }
    }
  }
  let command = args[index:]
  if command.length() >= 2 && command[0] == "mc" && command[1] == "compare-firmware" {
    let usage = "expected mc compare-firmware --same-device [--json] <before-reply> <after-reply>"
    let as_json = match command[2:] {
      ["--same-device", "--json", _, _] | ["--json", "--same-device", _, _] => true
      ["--same-device", _, _] => false
      _ => raise CliError(usage)
    }
    let before = command[command.length() - 2]
    let after = command[command.length() - 1]
    guard !before.is_empty() && !after.is_empty() else { raise CliError(usage) }
    guard !remote_options && !csv else {
      raise CliError("mc compare-firmware accepts no BMC or CSV options")
    }
    return CompareSavedFirmware(before, after, as_json~)
  }
  if command.length() >= 2 && command[0] == "chassis" && command[1] == "compare-poh" {
    let declared = command.length() > 2 && command[2] == "--same-device-in-order"
    let first = if declared { 3 } else { 2 }
    guard command.length() == first + 2 && command[first:].all(path => !path.is_empty()) else {
      raise CliError("expected chassis compare-poh [--same-device-in-order] <first-reply> <second-reply>")
    }
    guard !remote_options && !csv else {
      raise CliError("chassis compare-poh accepts no BMC or CSV options")
    }
    return CompareSavedPohCounters(command[first], command[first + 1], same_device_in_order=declared)
  }
  if command.length() >= 2 && command[0] == "chassis" &&
    (command[1] == "decode-restart-cause" || command[1] == "decode-poh") {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected chassis \{command[1]} <reply-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("chassis \{command[1]} accepts no BMC or CSV options")
    }
    return if command[1] == "decode-restart-cause" {
      ReadSavedRestartCause(command[2])
    } else {
      ReadSavedPohCounter(command[2])
    }
  }
  if command.length() >= 2 && command[0] == "chassis" && command[1] == "decode-status" {
    let full = command.length() == 4 && command[3] == "full"
    guard (command.length() == 3 || full) && !command[2].is_empty() else {
      raise CliError("expected chassis decode-status <status-reply> [full]")
    }
    guard !remote_options && !csv else {
      raise CliError("chassis decode-status accepts no BMC or CSV options")
    }
    return ReadSavedChassisStatus(command[2], full~)
  }
  if command.length() >= 2 && command[0] == "host" && command[1] == "decode-interface-status" {
    guard command.length() == 4 && !command[3].is_empty() else {
      raise CliError("expected host decode-interface-status <kcs|smic|bt> <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-interface-status accepts no BMC or CSV options")
    }
    let kind : @ipmi.HostInterfaceKind = match command[2] {
      "kcs" => Kcs
      "smic" => Smic
      "bt" => Bt
      _ => raise CliError("host status byte layout must be kcs, smic or bt")
    }
    return ReadHostInterfaceStatus(kind, command[3])
  }
  if command.length() >= 2 && command[0] == "host" && command[1] == "decode-ssif-sdr" {
    guard command.length() == 4 && !command[2].is_empty() && !command[3].is_empty() else {
      raise CliError("expected host decode-ssif-sdr <request-file> <read-blocks-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-ssif-sdr accepts no BMC or CSV options")
    }
    return ReadSavedSsifSdr(command[2], command[3])
  }
  if command.length() >= 2 && command[0] == "host" && command[1] == "decode-selftest" {
    guard command.length() == 4 && !command[2].is_empty() && !command[3].is_empty() else {
      raise CliError("expected host decode-selftest <request-file> <reply-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-selftest accepts no BMC or CSV options")
    }
    return ReadSavedSelfTest(command[2], command[3])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-legacy-channel" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sdr decode-legacy-channel <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-legacy-channel accepts no BMC or CSV options")
    }
    return ReadLegacySdrChannel(command[2])
  }
  if command.length() >= 2 && command[0] == "host" && command[1] == "decode-device-id" {
    guard command.length() == 5 && !command[3].is_empty() && !command[4].is_empty() else {
      raise CliError("expected host decode-device-id <kcs|smic|bt|ssif> <request-file> <reply-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-device-id accepts no BMC or CSV options")
    }
    let kind : @ipmi.HostInterfaceKind = match command[2] {
      "kcs" => Kcs
      "smic" => Smic
      "bt" => Bt
      "ssif" => Ssif
      _ => raise CliError("host Device ID framing must be kcs, smic, bt or ssif")
    }
    return ReadHostDeviceId(kind, command[3], command[4])
  }
  if command.length() >= 2 &&
    command[0] == "host" &&
    command[1] == "decode-spmi" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected host decode-spmi <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-spmi accepts no BMC or CSV options")
    }
    return ReadHostSpmi(command[2])
  }
  if command.length() >= 2 &&
    command[0] == "host" &&
    command[1] == "decode-smbios-ipmi" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected host decode-smbios-ipmi <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-smbios-ipmi accepts no BMC or CSV options")
    }
    return ReadHostSmbiosIpmi(command[2])
  }
  if command.length() >= 2 && command[0] == "host" && command[1] == "compare-declarations" {
    guard command.length() == 4 && !command[2].is_empty() && !command[3].is_empty() else {
      raise CliError("expected host compare-declarations <spmi-file> <smbios-type38-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host compare-declarations accepts no BMC or CSV options")
    }
    return CompareSavedHostDeclarations(command[2], command[3])
  }
  if command.length() >= 2 && command[0] == "host" && command[1] == "decode-capabilities" {
    guard command.length() == 4 && !command[3].is_empty() else {
      raise CliError("expected host decode-capabilities <ssif|kcs|smic|bt> <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-capabilities accepts no BMC or CSV options")
    }
    let kind : @ipmi.HostInterfaceKind = match command[2] {
      "ssif" => Ssif
      "kcs" => Kcs
      "smic" => Smic
      "bt" => Bt
      _ => raise CliError("host capability kind must be ssif, kcs, smic or bt")
    }
    return ReadHostCapabilities(kind, command[3])
  }
  if command.length() >= 2 && command[0] == "host" && command[1] == "decode-message-flags" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected host decode-message-flags <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-message-flags accepts no BMC or CSV options")
    }
    return ReadHostMessageFlags(command[2])
  }
  if command.length() >= 2 && command[0] == "host" && command[1] == "decode-event-buffer" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected host decode-event-buffer <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("host decode-event-buffer accepts no BMC or CSV options")
    }
    return ReadHostEventBuffer(command[2])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-bcd-name" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sdr decode-bcd-name <record-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-bcd-name accepts no BMC or CSV options")
    }
    return ReadSdrBcdName(command[2])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "compact-sharing" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sdr compact-sharing <record-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr compact-sharing accepts no BMC or CSV options")
    }
    return ReadSdrCompactSharing(command[2])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-calibration" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sdr decode-calibration <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-calibration accepts no BMC or CSV options")
    }
    return ReadSdrCalibration(command[2])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "threshold-metadata" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sdr threshold-metadata <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr threshold-metadata accepts no BMC or CSV options")
    }
    return ReadSdrThresholdMetadata(command[2])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-reading" {
    guard (command.length() == 5 || command.length() == 7) &&
      command[2:].all(value => !value.is_empty()) else {
      raise CliError("expected sdr decode-reading <record-file> <request-file> <reply-file> [<factors-request-file> <factors-reply-file>]")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-reading accepts no BMC or CSV options")
    }
    if command.length() == 7 {
      return ReadSavedSensorReadingWithFactors(command[2], command[3], command[4], command[5], command[6])
    }
    return ReadSavedSensorReading(command[2], command[3], command[4])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-thresholds" {
    guard command.length() == 5 && command[2:].all(value => !value.is_empty()) else {
      raise CliError("expected sdr decode-thresholds <record-file> <request-file> <reply-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-thresholds accepts no BMC or CSV options")
    }
    return ReadSavedSensorThresholds(command[2], command[3], command[4])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-hysteresis" {
    guard (command.length() == 3 || command.length() == 5) &&
      command[2:].all(value => !value.is_empty()) else {
      raise CliError("expected sdr decode-hysteresis <record-file> [<request-file> <reply-file>]")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-hysteresis accepts no BMC or CSV options")
    }
    if command.length() == 3 { return ReadStoredSensorHysteresis(command[2]) }
    return ReadSavedSensorHysteresis(command[2], command[3], command[4])
  }
  if command.length() >= 2 && command[0] == "sdr" &&
    (command[1] == "decode-sensor-type" || command[1] == "decode-event-enables" ||
     command[1] == "decode-event-status") {
    let subcommand = command[1]
    guard command.length() == 5 && command[2:].all(value => !value.is_empty()) else {
      raise CliError("expected sdr \{subcommand} <record-file> <request-file> <reply-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr \{subcommand} accepts no BMC or CSV options")
    }
    return match subcommand {
      "decode-sensor-type" => ReadSavedSensorType(command[2], command[3], command[4])
      "decode-event-enables" => ReadSavedSensorEventEnables(command[2], command[3], command[4])
      _ => ReadSavedSensorEventStatus(command[2], command[3], command[4])
    }
  }
  if command.length() >= 2 &&
    command[0] == "sdr" &&
    command[1] == "reassemble-device-record" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sdr reassemble-device-record <file>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr reassemble-device-record accepts no BMC or CSV options")
    }
    return ReadDeviceSdrFragments(command[2])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-device-info" {
    guard command.length() == 4 && command[2:].all(path => !path.is_empty()) else {
      raise CliError("expected sdr decode-device-info <info-request> <info-reply>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-device-info accepts no BMC or CSV options")
    }
    return ReadSavedDeviceSdrInfo(command[2], command[3])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "compare-device-info" {
    guard command.length() == 7 && command[2] == "--same-device-and-lun" &&
      command[3:].all(path => !path.is_empty()) else {
      raise CliError("expected sdr compare-device-info --same-device-and-lun <before-request> <before-reply> <after-request> <after-reply>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr compare-device-info accepts no BMC or CSV options")
    }
    return CompareDeviceSdrInfo(command[3], command[4], command[5], command[6])
  }
  if command.length() >= 2 && command[0] == "sdr" &&
    (command[1] == "reassemble-device-chain" || command[1] == "compare-device-count") {
    let compare = command[1] == "compare-device-count"
    let first_record = if compare { 5 } else { 3 }
    guard command.length() > first_record && command[2] == "--same-device-and-batch" &&
      command[3:].all(path => !path.is_empty()) else {
      let report = if compare { "<info-request> <info-reply> " } else { "" }
      raise CliError("expected sdr \{command[1]} --same-device-and-batch \{report}<file> [<file> ...]")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr \{command[1]} accepts no BMC or CSV options")
    }
    let paths = command[first_record:]
    guard paths.length() <= 4096 else {
      raise CliError("expected 1..4096 saved Device SDR records")
    }
    if compare {
      return CompareDeviceSdrCount(command[3], command[4], paths.to_owned())
    }
    return ReadDeviceSdrChain(paths.to_owned())
  }
  if command.length() >= 2 && (command[0] == "sel" || command[0] == "sdr") &&
    command[1] == "decode-allocation" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected \{command[0]} decode-allocation <reply-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("\{command[0]} decode-allocation accepts no BMC or CSV options")
    }
    return if command[0] == "sel" {
      ReadSavedSelAllocation(command[2])
    } else {
      ReadSavedSdrAllocation(command[2])
    }
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-time" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sdr decode-time <time-reply>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-time accepts no BMC or CSV options")
    }
    return ReadSavedRepositoryTime(command[2])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "decode-repository-info" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sdr decode-repository-info <info-reply>")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr decode-repository-info accepts no BMC or CSV options")
    }
    return ReadSavedRepositoryInfo(command[2])
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "compare-repository-count" {
    guard command.length() >= 5 && command[2] == "--same-repository-and-batch" &&
      command[3:].all(path => !path.is_empty()) else {
      raise CliError("expected sdr compare-repository-count --same-repository-and-batch <info-reply> <file> [<file> ...]")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr compare-repository-count accepts no BMC or CSV options")
    }
    let paths = command[4:]
    guard paths.length() <= 4096 else {
      raise CliError("expected 1..4096 saved SDR repository records")
    }
    return CompareRepositorySdrCount(command[3], paths.to_owned())
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "reassemble-repository-chain" {
    let raw = command.length() > 3 && command[3] == "--raw"
    let start = if raw { 4 } else { 3 }
    guard command.length() > start && command[2] == "--same-repository-and-batch" &&
      command[start:].all(path => !path.is_empty()) else {
      raise CliError("expected sdr reassemble-repository-chain --same-repository-and-batch [--raw] <file> [<file> ...]")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr reassemble-repository-chain accepts no BMC or CSV options")
    }
    let paths = command[start:]
    guard paths.length() <= 4096 else {
      raise CliError("expected 1..4096 saved SDR repository records")
    }
    return ReadRepositorySdrChain(paths.to_owned(), raw~)
  }
  if command.length() >= 2 && command[0] == "sdr" && command[1] == "reassemble-repository-record" {
    let raw = command.length() == 4 && command[3] == "raw"
    guard (command.length() == 3 || raw) && !command[2].is_empty() else {
      raise CliError("expected sdr reassemble-repository-record <file> [raw]")
    }
    guard !remote_options && !csv else {
      raise CliError("sdr reassemble-repository-record accepts no BMC or CSV options")
    }
    return ReadRepositorySdrFragments(command[2], raw~)
  }
  if command.length() >= 2 &&
    (command[0] == "sel" || command[0] == "sdr") &&
    command[1] == "readraw" {
    let group = command[0]
    let json = if group == "sel" && command.length() > 2 {
      match command[2] {
        "--json" => Some(SelJsonV1)
        "--json-with-source" => Some(SelJsonWithSource)
        _ => None
      }
    } else {
      None
    }
    let path_index = if json is Some(_) { 3 } else { 2 }
    guard command.length() == path_index + 1 && !command[path_index].is_empty() else {
      let mode = if group == "sel" { " [--json|--json-with-source]" } else { "" }
      raise CliError("expected \{group} readraw\{mode} <file>")
    }
    guard !remote_options else {
      raise CliError("\{group} readraw accepts -c but no BMC options")
    }
    if group == "sel" {
      guard !(json is Some(_) && csv) else {
        raise CliError("sel readraw \{command[2]} cannot be combined with -c")
      }
      return ReadSelCapture(command[path_index], csv~, json~)
    }
    return ReadSdrCapture(command[2], csv~)
  }
  if command.length() >= 2 && command[0] == "sel" && command[1] == "ereadraw" {
    guard !remote_options && !csv else {
      raise CliError("sel ereadraw accepts no BMC or CSV options")
    }
    return match command[2:] {
      [path] if !path.is_empty() && !path.has_prefix("--") =>
        ReadExtendedSelCapture(path, None)
      ["--same-controller-and-batch", sdr, sel] if !sdr.is_empty() && !sel.is_empty() =>
        ReadExtendedSelCapture(sel, Some(sdr))
      _ =>
        raise CliError(
          "expected sel ereadraw [--same-controller-and-batch <sdr-file>] <sel-file>",
        )
    }
  }
  if command.length() >= 2 && command[0] == "sel" && command[1] == "decode-time" {
    guard command.length() == 4 && command[2:].all(path => !path.is_empty()) else {
      raise CliError("expected sel decode-time <time-reply> <utc-offset-reply>")
    }
    guard !remote_options && !csv else {
      raise CliError("sel decode-time accepts no BMC or CSV options")
    }
    return ReadSavedSelTime(command[2], command[3])
  }
  if command.length() >= 2 && command[0] == "sel" && command[1] == "decode-info" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected sel decode-info <info-reply>")
    }
    guard !remote_options && !csv else {
      raise CliError("sel decode-info accepts no BMC or CSV options")
    }
    return ReadSavedSelInfo(command[2])
  }
  if command.length() >= 2 && command[0] == "sel" && command[1] == "compare-entry-count" {
    guard command.length() >= 4 && command[2] == "--same-log-and-batch" && !command[3].is_empty() else {
      raise CliError("expected sel compare-entry-count --same-log-and-batch <info-reply> [<request> <reply> ...]")
    }
    guard !remote_options && !csv else {
      raise CliError("sel compare-entry-count accepts no BMC or CSV options")
    }
    return CompareSavedSelCount(command[3], saved_sel_pair_paths(command[4:]))
  }
  if command.length() >= 2 && command[0] == "sel" && command[1] == "decode-entry-chain" {
    let raw = command.length() > 3 && command[3] == "--raw"
    let start = if raw { 4 } else { 3 }
    guard command.length() >= start + 2 && command[2] == "--same-log-and-batch" else {
      raise CliError("expected sel decode-entry-chain --same-log-and-batch [--raw] <request> <reply> [<request> <reply> ...]")
    }
    guard !remote_options && !csv else {
      raise CliError("sel decode-entry-chain accepts no BMC or CSV options")
    }
    return ReadSavedSelChain(saved_sel_pair_paths(command[start:]), raw~)
  }
  if command.length() >= 2 && command[0] == "sel" && command[1] == "decode-entry" {
    let raw = command.length() == 5 && command[4] == "raw"
    guard (command.length() == 4 || raw) && !command[2].is_empty() &&
      !command[3].is_empty() else {
      raise CliError("expected sel decode-entry <request-file> <reply-file> [raw]")
    }
    guard !remote_options && !csv else {
      raise CliError("sel decode-entry accepts no BMC or CSV options")
    }
    return ReadSavedSelEntry(command[2], command[3], raw~)
  }
  if command.length() >= 2 &&
    (command[0] == "sel" || command[0] == "sdr") &&
    command[1] == "compare-captures" {
    let group = command[0]
    let (before, after, as_json) = two_capture_paths(command, group + " compare-captures")
    guard !remote_options && !csv else {
      raise CliError("\{group} compare-captures accepts no BMC or CSV options")
    }
    if group == "sel" {
      return CompareSelCaptures(before, after, as_json~)
    }
    return CompareSdrCaptures(before, after, as_json~)
  }
  if command.length() >= 2 && command[0] == "fru" && command[1] == "decode" {
    let usage = "expected fru decode <file> [inventory|file-ids|power|input|power-signals|rails|rail-voltage|system-guid|management-names|compatibility|internal-use raw]"
    let internal_raw = command.length() == 5 && command[3] == "internal-use" && command[4] == "raw"
    guard (command.length() == 3 || command.length() == 4 || internal_raw) &&
      !command[2].is_empty() else {
      raise CliError(usage)
    }
    guard !remote_options && !csv else {
      raise CliError("fru decode accepts no BMC or CSV options")
    }
    let view : FruImageView = match command.get(3) {
      None | Some("inventory") => InventoryFields
      Some("file-ids") => FileIds
      Some("internal-use") if internal_raw => InternalUseRaw
      Some("power") => PowerSupplies
      Some("input") => PowerInput
      Some("power-signals") => PowerSignals
      Some("rails") => DcRails
      Some("rail-voltage") => RailVoltage
      Some("system-guid") => SystemGuid
      Some("management-names") => ManagementNames
      Some("compatibility") => Compatibility
      Some(_) => raise CliError(usage)
    }
    return ReadFruImage(command[2], view)
  }
  if command.length() >= 2 && command[0] == "fru" && command[1] == "compare-image-length" {
    guard command.length() == 5 && command[2] == "--same-record-and-capture" &&
      command[3:].all(path => !path.is_empty()) else {
      raise CliError("expected fru compare-image-length --same-record-and-capture <info-reply> <image-file>")
    }
    guard !remote_options && !csv else {
      raise CliError("fru compare-image-length accepts no BMC or CSV options")
    }
    return CompareFruImageLength(command[3], command[4])
  }
  if command.length() >= 2 && command[0] == "fru" && command[1] == "decode-info" {
    guard command.length() == 3 && !command[2].is_empty() else {
      raise CliError("expected fru decode-info <info-reply>")
    }
    guard !remote_options && !csv else {
      raise CliError("fru decode-info accepts no BMC or CSV options")
    }
    return ReadSavedFruAreaInfo(command[2])
  }
  if command.length() >= 2 && command[0] == "fru" && command[1] == "reassemble" {
    let raw = command.length() == 4 && command[3] == "raw"
    guard (command.length() == 3 || raw) && !command[2].is_empty() else {
      raise CliError("expected fru reassemble <file> [raw]")
    }
    guard !remote_options && !csv else {
      raise CliError("fru reassemble accepts no BMC or CSV options")
    }
    return ReadSavedFruCapture(command[2], raw~)
  }
  if command.length() >= 2 &&
    command[0] == "fru" &&
    command[1] == "compare-identity" {
    let (before, after, as_json) = two_capture_paths(command, "fru compare-identity")
    guard !remote_options && !csv else {
      raise CliError("fru compare-identity accepts no BMC or CSV options")
    }
    return CompareFruIdentity(before, after, as_json~)
  }
  if command.length() >= 2 && command[0] == "fru" &&
    command[1] == "inspect-slot" {
    let as_json = command.length() > 2 && command[2] == "--json"
    let paths = command[(if as_json { 3 } else { 2 }):]
    guard (paths.length() == 5 || paths.length() == 6) &&
      paths.iter().all(path => !path.is_empty()) else {
      raise CliError("expected fru inspect-slot [--json] <sdr-file> <sensor-request> <sensor-reply> <fru-request> <fru-reply> [<fru-image>]")
    }
    guard !remote_options && !csv else {
      raise CliError("fru inspect-slot accepts no BMC or CSV options")
    }
    let image = if paths.length() == 6 { Some(paths[5]) } else { None }
    return InspectSavedFruSlot(
      paths[0], paths[1], paths[2], paths[3], paths[4], image, as_json~,
    )
  }
  let read_command = if sdr_diagnostic_command(command) is Some(named) {
    named
  } else if command.length() >= 4 &&
    command[0] == "chassis" &&
    command[1] == "bootparam" &&
    command[2] == "get" {
    let parameter = number(command[3], 0, 255) & 127
    guard parameter <= 7 else {
      raise CliError("only boot parameters 0 through 7 are supported")
    }
    BootParameter(
      parameter.to_byte(),
      if command.length() >= 5 {
        number(command[4], 0, 255).to_byte()
      } else {
        b'\x00'
      },
    )
  } else if command.length() >= 5 &&
    command[0] == "chassis" &&
    command[1] == "bootmbox" &&
    command[2] == "get" &&
    command[3] == "block" {
    // Negative reference values enumerate. This CLI only reads explicit blocks.
    BootParameter(7, (number(command[4], 0, 32767) & 255).to_byte())
  } else if command.length() >= 2 &&
    command[0] == "chassis" &&
    command[1] == "restart_cause" {
    RestartCause
  } else if command.length() >= 3 &&
    command[0] == "chassis" &&
    command[1] == "policy" &&
    command[2] == "list" {
    PowerPolicies
  } else if command.length() >= 2 &&
    command[0] == "chassis" &&
    command[1] == "status" {
    ChassisStatus(power_only=false)
  } else if (
      command.length() >= 2 && command[0] == "power" && command[1] == "status"
    ) ||
    (
      command.length() >= 3 &&
      command[0] == "chassis" &&
      command[1] == "power" &&
      command[2] == "status"
    ) {
    ChassisStatus(power_only=true)
  } else if command.length() == 2 &&
    command[0] == "dcmi" &&
    command[1] == "discover" {
    DcmiDiscover
  } else if command.length() == 2 &&
    command[0] == "dcmi" &&
    command[1] == "asset_tag" {
    DcmiAssetTag
  } else if command.length() == 2 &&
    command[0] == "dcmi" &&
    command[1] == "get_mc_id_string" {
    DcmiControllerId
  } else if command.length() == 3 &&
    command[0] == "dcmi" &&
    command[1] == "power" &&
    command[2] == "reading" {
    DcmiPowerReading
  } else if command.length() == 3 &&
    command[0] == "dcmi" &&
    command[1] == "power" &&
    command[2] == "get_limit" {
    DcmiPowerLimit
  } else if command.length() == 2 &&
    command[0] == "dcmi" &&
    command[1] == "get_temp_reading" {
    DcmiGetTempReading
  } else if command.length() == 3 &&
    command[0] == "session" &&
    command[1] == "info" &&
    command[2] == "all" {
    SessionAll
  } else if command.length() == 3 &&
    command[0] == "session" &&
    command[1] == "info" &&
    command[2] == "active" {
    SessionActive
  } else if command.length() == 4 &&
    command[0] == "session" &&
    command[1] == "info" &&
    command[2] == "id" {
    SessionId(session_number(command[3]))
  } else if command.length() == 4 &&
    command[0] == "session" &&
    command[1] == "info" &&
    command[2] == "handle" {
    SessionHandle(session_number(command[3]))
  } else if command.length() == 2 && command[0] == "sol" && command[1] == "status" {
    guard !csv else { raise CliError("sol status does not support CSV") }
    SolStatus
  } else if command.length() == 4 && command[0] == "sol" && command[1] == "config" {
    guard !csv else { raise CliError("sol config does not support CSV") }
    let channel = number(command[2], 1, 14)
    guard channel <= 11 || channel == 14 else {
      raise CliError("SOL configuration channel must be 1..11 or 14")
    }
    let field : SolConfigField = match command[3] {
      "enabled" => SolEnabled
      "buffering" => SolBuffering
      "retries" => SolRetries
      "nonvolatile-bit-rate" => SolRateNonvolatile
      "volatile-bit-rate" => SolRateVolatile
      _ => raise CliError("sol config requires a supported configuration field")
    }
    SolConfiguration(channel, field)
  } else if command.length() == 3 && command[0] == "channel" && command[1] == "payload-support" {
    ChannelPayloadSupport(payload_channel_selector(command[2]))
  } else if command.length() == 4 && command[0] == "channel" && command[1] == "payload-version" {
    let channel = payload_channel_selector(command[2])
    let kind : @ipmi.StandardPayload = match command[3] {
      "ipmi" => IpmiMessaging
      "sol" => SerialOverLan
      _ => raise CliError("payload version requires ipmi or sol")
    }
    ChannelPayloadVersion(channel, kind)
  } else if command.length() == 4 &&
    command[0] == "channel" &&
    command[1] == "authcap" {
    ChannelAuthCapabilities(
      user_channel(command[2]),
      authcap_privilege(command[3]),
    )
  } else if (command.length() == 3 || command.length() == 4) &&
    command[0] == "channel" &&
    command[1] == "getciphers" {
    let payload = match command[2] {
      "ipmi" => @ipmi.CipherPayload::Ipmi
      "sol" => @ipmi.CipherPayload::Sol
      _ => raise CliError("only ipmi or sol cipher payload is supported")
    }
    ChannelGetCiphers(
      payload,
      if command.length() == 4 {
        user_channel(command[3])
      } else {
        14
      },
    )
  } else if (command.length() == 2 || command.length() == 3) &&
    command[0] == "channel" &&
    command[1] == "info" {
    ChannelInfo(
      if command.length() == 3 {
        user_channel(command[2])
      } else {
        14
      },
    )
  } else if (command.length() == 3 || command.length() == 4) &&
    command[0] == "channel" &&
    command[1] == "getaccess" {
    ChannelGetAccess(
      user_channel(command[2]),
      if command.length() == 4 {
        Some(number(command[3], 1, 63))
      } else {
        None
      },
    )
  } else if (command.length() == 2 || command.length() == 3) &&
    command[0] == "user" &&
    command[1] == "list" {
    UserList(if command.length() >= 3 { user_channel(command[2]) } else { 14 })
  } else if (command.length() == 2 || command.length() == 3) &&
    command[0] == "user" &&
    command[1] == "summary" {
    UserSummary(
      if command.length() >= 3 {
        user_channel(command[2])
      } else {
        14
      },
    )
  } else if command.length() >= 2 &&
    command[0] == "sel" &&
    (command[1] == "list" || command[1] == "elist") {
    let extended = command[1] == "elist"
    let selection : SelSelection = match command[2:] {
      [] => All
      ["first", count] => First(number(count, 0, 2147483647))
      ["last", count] => Last(number(count, 0, 2147483647))
      [count] if count != "first" && count != "last" => {
        let count = number(count, -2147483647, 2147483647)
        if count < 0 {
          Last(-count)
        } else {
          First(count)
        }
      }
      _ =>
        raise CliError(
          "expected sel list|elist [<count>|first <count>|last <count>]",
        )
    }
    SelList(selection, extended~)
  } else if command.length() >= 2 &&
    command[0] == "sel" &&
    command[1] == "writeraw" {
    match command[2:] {
      [path] if !path.is_empty() => SelWriteRaw(path)
      _ => raise CliError("expected sel writeraw <new-file>")
    }
  } else if command.length() == 3 && command[0] == "sel" && command[1] == "get" {
    SelGet(number(command[2], 1, 65534))
  } else if command.length() == 3 && command[0] == "sel" && command[1] == "time" {
    match command[2] {
      "get" => SelTimeGet
      "utc-offset" => SelTimeUtcOffset
      _ => raise CliError("expected sel time get or sel time utc-offset")
    }
  } else if command.length() >= 2 && command[0] == "sel" && command[1] == "aux-info" {
    match command[2:] {
      ["mca"] => SelAuxiliaryInfo(MachineCheckLog)
      ["oem1"] => SelAuxiliaryInfo(OemLogOne)
      ["oem2"] => SelAuxiliaryInfo(OemLogTwo)
      _ => raise CliError("expected sel aux-info mca|oem1|oem2")
    }
  } else if command.length() == 3 &&
    command[0] == "sel" &&
    command[1] == "receiver" &&
    command[2] == "get" {
    SelEventReceiver
  } else if command.length() >= 1 &&
    command[0] == "sel" &&
    (command.length() == 1 || command[1] == "info") {
    SelInfo
  } else if command.length() >= 2 && command[0] == "fru" && command[1] == "read" {
    match command[2:] {
      [id, path] if !path.is_empty() =>
        FruRead(number(id, 0, 254).to_byte(), path)
      _ => raise CliError("expected fru read <0..254> <new-file>")
    }
  } else if command.length() == 3 && command[0] == "fru" && command[1] == "info" {
    FruAreaInfo(number(command[2], 0, 254).to_byte())
  } else if command.length() == 3 &&
    command[0] == "fru" &&
    command[1] == "retry-busy" {
    FruRetryBusy(number(command[2], 0, 254).to_byte())
  } else if command.length() == 3 &&
    command[0] == "fru" &&
    (command[1] == "power" || command[1] == "rails") {
    let id = number(command[2], 0, 254).to_byte()
    if command[1] == "power" {
      FruPower(id)
    } else {
      FruRails(id)
    }
  } else if command.length() >= 2 &&
    command[0] == "fru" &&
    (command[1] == "print" || command[1] == "list") {
    match command.get(2) {
      Some(argument) => FruPrint(argument)
      None if command[1] == "print" => FruPrintAll
      _ => raise CliError("fru list requires a local FRU ID")
    }
  } else if command.length() >= 2 && command[0] == "sdr" && command[1] == "info" {
    SdrInfo
  } else if command.length() == 2 &&
    command[0] == "sdr" &&
    command[1] == "allocation" {
    SdrAllocation
  } else if command.length() == 3 &&
    command[0] == "sdr" &&
    command[1] == "time" &&
    command[2] == "get" {
    SdrTimeGet
  } else if command.length() >= 2 &&
    command[0] == "sdr" &&
    command[1] == "device-info" {
    match command[2:] {
      [] | ["sensors"] => SdrDeviceInfo(LocalLunSensors)
      ["records"] => SdrDeviceInfo(DeviceRecords)
      _ => raise CliError("sdr device-info accepts only sensors or records")
    }
  } else if command.length() == 3 &&
    command[0] == "sdr" &&
    command[1] == "device-record" {
    SdrDeviceRecord(
      if command[2] == "first" { 0 } else { number(command[2], 1, 65534) },
    )
  } else if command.length() == 3 &&
    command[0] == "sdr" &&
    command[1] == "repository-header" {
    SdrRepositoryHeader(
      match command[2] {
        "first" => 0
        "last" => 65535
        argument => number(argument, 1, 65534)
      },
    )
  } else if command.length() >= 2 &&
    command[0] == "sensor" &&
    command[1] == "reading" {
    SensorReading(command[2:].to_owned())
  } else if command.length() >= 2 &&
    command[0] == "sensor" &&
    command[1] == "get" {
    guard command.length() == 3 && !command[2].is_empty() && !csv else {
      raise CliError("expected sensor get <one-name> without CSV")
    }
    SensorGet(command[2])
  } else if command.length() == 2 &&
    command[0] == "sensor" &&
    command[1] == "list" {
    SensorList
  } else if command.length() >= 2 && command[0] == "sdr" && command[1] == "type" {
    SdrType(command.get(2))
  } else if command.length() >= 2 &&
    command[0] == "sdr" &&
    command[1] == "entity" {
    guard command.length() == 3 else {
      raise CliError("sdr entity requires one decimal ID or ID.instance")
    }
    SdrEntity(sdr_entity_selector(command[2]))
  } else if command.length() >= 2 &&
    command[0] == "sdr" &&
    command[1] == "elist" {
    match command[2:] {
      [] => SdrExtendedList(Sensors)
      ["all"] => SdrExtendedList(All)
      ["full"] => SdrExtendedList(Full)
      ["compact"] => SdrExtendedList(Compact)
      ["event"] => SdrMetadataList(EventOnly(extended=true))
      ["fru"] => SdrMetadataList(FruLocators)
      ["mcloc"] => SdrMetadataList(McLocators)
      ["generic"] => SdrMetadataList(GenericLocators)
      _ => raise CliError("unsupported read command; see -h")
    }
  } else if (command.length() == 2 || command.length() == 3) &&
    command[0] == "sdr" &&
    command[1] == "list" {
    match command[2:] {
      [] => SdrList(Sensors)
      ["all"] => SdrList(All)
      ["full"] => SdrList(Full)
      ["compact"] => SdrList(Compact)
      ["event"] => SdrMetadataList(EventOnly(extended=false))
      _ => raise CliError("unsupported read command; see -h")
    }
  } else if command.length() == 2 && command[0] == "chassis" && command[1] == "capabilities" {
    ChassisCapabilities
  } else if command.length() >= 2 &&
    command[0] == "chassis" &&
    command[1] == "identify" {
    match command.get(2) {
      None => Identify("")
      Some("") => raise CliError("chassis identify argument must not be empty")
      Some(argument) => Identify(argument)
    }
  } else if command.length() >= 2 &&
    command[0] == "chassis" &&
    command[1] == "poh" {
    PowerOnHours
  } else if command.length() >= 2 &&
    command[0] == "chassis" &&
    command[1] == "power" {
    PowerControl(if command.length() >= 3 { command[2] } else { "help" })
  } else if command.length() >= 1 && command[0] == "power" {
    PowerControl(if command.length() >= 2 { command[1] } else { "help" })
  } else if command.length() >= 2 &&
    command[1] == "selftest" &&
    (command[0] == "mc" || command[0] == "bmc" || command[0] == "chassis") {
    SelfTest(chassis=command[0] == "chassis")
  } else if command.length() >= 2 &&
    (command[0] == "mc" || command[0] == "bmc") &&
    command[1] == "getsysinfo" {
    SystemInfo(if command.length() >= 3 { command[2] } else { "" })
  } else if command.length() >= 2 &&
    (command[0] == "mc" || command[0] == "bmc") &&
    command[1] == "guid" {
    DeviceGuid(if command.length() >= 3 { command[2] } else { "auto" })
  } else if command.length() >= 2 &&
    (command[0] == "mc" || command[0] == "bmc") &&
    command[1] == "controller-guid" {
    guard command.length() == 2 && !csv else {
      raise CliError("expected mc controller-guid without extra or CSV options")
    }
    ControllerGuid
  } else if command.length() >= 2 &&
    (command[0] == "mc" || command[0] == "bmc") &&
    command[1] == "info" {
    DeviceInfo
  } else if command.length() >= 2 &&
    (command[0] == "mc" || command[0] == "bmc") &&
    command[1] == "getenables" {
    Enables
  } else if command.length() == 3 &&
    (command[0] == "mc" || command[0] == "bmc") &&
    command[1] == "acpi" &&
    command[2] == "get" {
    ReportedAcpiPowerState
  } else if command.length() >= 3 &&
    (command[0] == "mc" || command[0] == "bmc") &&
    command[1] == "watchdog" &&
    command[2] == "get" {
    Watchdog
  } else if (command.length() == 2 || command.length() == 3) &&
    command[0] == "lan" &&
    (command[1] == "print" || command[1] == "printconf") {
    LanPrint
  } else if command.length() >= 2 && command[0] == "lan6" &&
    ["router-policy", "router-slots", "router-prefix-status", "router-hop-limit"].contains(command[1]) {
    guard !csv else { raise CliError("LAN6 router diagnostics do not support CSV") }
    match (command[1], command.length()) {
      ("router-policy", 3) => Lan6RouterPolicy(number(command[2], 1, 14))
      ("router-slots", 3) => Lan6RouterSlots(number(command[2], 1, 14))
      ("router-prefix-status", 4) =>
        Lan6RouterPrefixStatus(number(command[2], 1, 14), number(command[3], 0, 254).to_byte())
      ("router-hop-limit", 3) => Lan6RouterHopLimit(number(command[2], 1, 14))
      _ => raise CliError("expected LAN6 router diagnostic with a channel and any required set index")
    }
  } else if (command.length() == 4 || command.length() == 5) &&
    command[0] == "lan6" &&
    command[1].to_lower() == "print" {
    let field = match (command[3].to_lower(), command.length()) {
      ("support", 4) => Lan6Field::Support
      ("enables", 4) => AddressingEnables
      ("traffic_class", 4) => TrafficClass
      ("static_hops", 4) => StaticHops
      ("flow_label", 4) => FlowLabel
      ("status", 4) => AddressStatus
      ("static_addr", 5) => StaticAddress(number(command[4], 0, 255).to_byte())
      ("dynamic_addr", 5) =>
        DynamicAddress(number(command[4], 0, 255).to_byte())
      _ => raise CliError("unsupported read command; see -h")
    }
    Lan6Print(field, number(command[2], 1, 14))
  } else if (command.length() == 3 || command.length() == 4) &&
    command[0] == "lan" &&
    command[1] == "stats" &&
    command[2] == "get" {
    Statistics
  } else if command.length() >= 3 &&
    command.length() <= 5 &&
    command[0] == "lan" &&
    command[1] == "alert" &&
    command[2].to_lower() == "print" {
    Alerts(
      if command.length() == 5 {
        Some(number(command[4], 0, 255))
      } else {
        None
      },
    )
  } else {
    raise CliError("unsupported read command; see -h")
  }
  let channel = match read_command {
    LanPrint =>
      if command.length() == 3 {
        Some(number(command[2], 1, 14))
      } else {
        None
      }
    Statistics | Alerts(_) =>
      if command.length() >= 4 {
        Some(number(command[3], 1, 14))
      } else {
        None
      }
    // Reference MC/chassis dispatchers ignore trailing arguments to these reads.
    DeviceInfo
    | Lan6Print(_, _)
    | Lan6RouterPolicy(_)
    | Lan6RouterSlots(_)
    | Lan6RouterPrefixStatus(_, _)
    | Lan6RouterHopLimit(_)
    | DeviceGuid(_)
    | ControllerGuid
    | SystemInfo(_)
    | Enables
    | Watchdog
    | ReportedAcpiPowerState
    | SelfTest(_)
    | ChassisStatus(_)
    | ChassisCapabilities
    | PowerControl(_)
    | PowerOnHours
    | Identify(_)
    | SdrInfo
    | SdrAllocation
    | SdrTimeGet
    | SdrDeviceInfo(_)
    | SdrDeviceRecord(_)
    | SdrDeviceDump(_)
    | SdrRepositoryHeader(_)
    | SdrType(_)
    | SdrEntity(_)
    | SdrGet(_)
    | SdrDump(_)
    | SdrHysteresis(_)
    | SdrEventEnables(_)
    | SdrEventStatus(_)
    | SdrReportedType(_)
    | SdrFactors(_, _)
    | SdrDynamicValue(_)
    | SdrDynamicThresholds(_)
    | SdrThresholds(_)
    | SdrMetadataList(_)
    | SdrList(_)
    | SdrExtendedList(_)
    | SensorList
    | SensorReading(_)
    | SensorGet(_)
    | FruPrint(_)
    | FruPrintAll
    | FruRead(_, _)
    | FruAreaInfo(_)
    | FruRetryBusy(_)
    | FruPower(_)
    | FruRails(_)
    | SelInfo
    | SelList(_, ..)
    | SelGet(_)
    | SelWriteRaw(_)
    | SelTimeGet
    | SelTimeUtcOffset
    | SelAuxiliaryInfo(_)
    | SelEventReceiver
    | UserSummary(_)
    | UserList(_)
    | ChannelGetAccess(_, _)
    | ChannelInfo(_)
    | ChannelPayloadSupport(_)
    | ChannelPayloadVersion(_, _)
    | SolStatus
    | SolConfiguration(_, _)
    | ChannelGetCiphers(_, _)
    | ChannelAuthCapabilities(_, _)
    | DcmiDiscover
    | DcmiAssetTag
    | DcmiControllerId
    | DcmiPowerReading
    | DcmiPowerLimit
    | DcmiGetTempReading
    | SessionActive
    | SessionAll
    | SessionId(_)
    | SessionHandle(_)
    | PowerPolicies
    | RestartCause
    | BootParameter(_, _) => None
  }
  guard !host.is_empty() && !username.is_empty() && environment_password else {
    raise CliError("-H, -U and -E are required; see -h")
  }
  Read(
    { host, port, username, exchange_timeout_ms, channel, csv, },
    read_command,
  )
}
