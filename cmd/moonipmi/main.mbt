///|
let usage : String =
  #|Usage: moonipmi [options] lan print|printconf [channel]
  #|       moonipmi [options] lan6 print <channel> support|enables|status
  #|       moonipmi [options] lan6 print <channel> traffic_class|static_hops|flow_label
  #|       moonipmi [options] lan6 print <channel> static_addr <index>
  #|       moonipmi [options] lan6 print <channel> dynamic_addr <index>
  #|       moonipmi [options] lan6 router-policy <channel>
  #|       moonipmi [options] lan6 router-slots <channel>
  #|       moonipmi [options] lan6 router-prefix-status <channel> <0..254>
  #|       moonipmi [options] lan6 router-hop-limit <channel>
  #|       moonipmi [options] lan stats get [channel]
  #|       moonipmi [options] lan alert print [channel [destination]]
  #|       moonipmi [options] mc getenables
  #|       moonipmi [options] mc acpi get
  #|       moonipmi [options] mc info
  #|       moonipmi mc compare-firmware --same-device [--json] <before-reply> <after-reply>
  #|       moonipmi [options] mc guid [auto|smbios|ipmi|rfc|dump]
  #|       moonipmi [options] mc controller-guid
  #|       moonipmi [options] mc getsysinfo <argument>
  #|       moonipmi [options] mc watchdog get
  #|       moonipmi [options] mc selftest | chassis selftest
  #|       moonipmi [options] chassis status
  #|       moonipmi chassis decode-status <status-reply> [full]
  #|       moonipmi chassis decode-restart-cause <reply-file>
  #|       moonipmi chassis decode-poh <reply-file>
  #|       moonipmi chassis compare-poh [--same-device-in-order] <first-reply> <second-reply>
  #|       moonipmi [options] chassis capabilities
  #|       moonipmi [options] chassis power status | power status
  #|       moonipmi [options] chassis power <action> | power <action>
  #|       moonipmi [options] chassis poh
  #|       moonipmi [options] chassis identify [interval|force]
  #|       moonipmi [options] sdr info
  #|       moonipmi [options] sdr allocation
  #|       moonipmi [options] sdr time get
  #|       moonipmi [options] sdr device-info [sensors|records]
  #|       moonipmi [options] sdr device-record <first|1..65534>
  #|       moonipmi [options] sdr device-dump <new-file>
  #|       moonipmi [options] sdr repository-header <first|last|1..65534>
  #|       moonipmi [options] sdr list [all|full|compact|event]
  #|       moonipmi [options] sdr elist [all|full|compact|event|fru|mcloc|generic]
  #|       moonipmi [options] sdr type [list|<sensor type name>]
  #|       moonipmi [options] sdr entity <id>[.<instance>]
  #|       moonipmi [options] sdr get <name>
  #|       moonipmi [options] sdr dump <new-file>
  #|       moonipmi [options] sdr hysteresis <name>
  #|       moonipmi [options] sdr event-enables <name>
  #|       moonipmi [options] sdr event-status <name>
  #|       moonipmi [options] sdr sensor-type <name>
  #|       moonipmi [options] sdr factors <name> <0..255>
  #|       moonipmi [options] sdr dynamic-value <name>
  #|       moonipmi [options] sdr dynamic-thresholds <name>
  #|       moonipmi [options] sdr thresholds <name>
  #|       moonipmi [-c] sdr readraw <file>
  #|       moonipmi sdr decode-bcd-name <record-file>
  #|       moonipmi sdr compact-sharing <record-file>
  #|       moonipmi sdr decode-calibration <file>
  #|       moonipmi sdr threshold-metadata <file>
  #|       moonipmi sdr decode-reading <record-file> <request-file> <reply-file> [<factors-request-file> <factors-reply-file>]
  #|       moonipmi sdr decode-thresholds <record-file> <request-file> <reply-file>
  #|       moonipmi sdr decode-hysteresis <record-file> [<request-file> <reply-file>]
  #|       moonipmi sdr decode-sensor-type <record-file> <request-file> <reply-file>
  #|       moonipmi sdr decode-event-enables <record-file> <request-file> <reply-file>
  #|       moonipmi sdr decode-event-status <record-file> <request-file> <reply-file>
  #|       moonipmi sdr reassemble-device-record <file>
  #|       moonipmi sdr reassemble-device-chain --same-device-and-batch <file> [<file> ...]
  #|       moonipmi sdr decode-device-info <info-request> <info-reply>
  #|       moonipmi sdr compare-device-info --same-device-and-lun <before-request> <before-reply> <after-request> <after-reply>
  #|       moonipmi sdr compare-device-count --same-device-and-batch <info-request> <info-reply> <file> [<file> ...]
  #|       moonipmi sdr reassemble-repository-chain --same-repository-and-batch [--raw] <file> [<file> ...]
  #|       moonipmi sdr decode-repository-info <info-reply>
  #|       moonipmi sdr decode-time <time-reply>
  #|       moonipmi sdr decode-allocation <reply-file>
  #|       moonipmi sdr compare-repository-count --same-repository-and-batch <info-reply> <file> [<file> ...]
  #|       moonipmi sdr reassemble-repository-record <file> [raw]
  #|       moonipmi sdr compare-captures [--json] <before-file> <after-file>
  #|       moonipmi sdr decode-legacy-channel <file>
  #|       moonipmi host decode-capabilities <ssif|kcs|smic|bt> <file>
  #|       moonipmi host decode-interface-status <kcs|smic|bt> <file>
  #|       moonipmi host decode-ssif-sdr <request-file> <read-blocks-file>
  #|       moonipmi host decode-selftest <request-file> <reply-file>
  #|       moonipmi host decode-spmi <file>
  #|       moonipmi host decode-smbios-ipmi <file>
  #|       moonipmi host compare-declarations <spmi-file> <smbios-type38-file>
  #|       moonipmi host decode-device-id <kcs|smic|bt|ssif> <request-file> <reply-file>
  #|       moonipmi host decode-message-flags <file>
  #|       moonipmi host decode-event-buffer <file>
  #|       moonipmi [options] sensor list
  #|       moonipmi [options] sensor reading <id>...
  #|       moonipmi [options] sensor get <name>
  #|       moonipmi [options] fru print [id] | fru list <id>
  #|       moonipmi [options] fru read <0..254> <new-file>
  #|       moonipmi [options] fru info <0..254>
  #|       moonipmi [options] fru power <id> | fru rails <id>
  #|       moonipmi fru decode <file> [inventory|file-ids|power|input|power-signals|rails|rail-voltage|system-guid|management-names|compatibility|internal-use raw]
  #|       moonipmi fru decode-info <info-reply>
  #|       moonipmi fru compare-image-length --same-record-and-capture <info-reply> <image-file>
  #|       moonipmi fru reassemble <file> [raw]
  #|       moonipmi fru compare-identity [--json] <before-file> <after-file>
  #|       moonipmi fru inspect-slot [--json] <sdr-file> <sensor-request> <sensor-reply> <fru-request> <fru-reply> [<fru-image>]
  #|       moonipmi [options] fru retry-busy <0..254>
  #|       moonipmi [options] sel [info]
  #|       moonipmi [options] sel list|elist [<count>|first <count>|last <count>]
  #|       moonipmi [options] sel get <1..65534>
  #|       moonipmi [options] sel writeraw <new-file>
  #|       moonipmi [options] sel time get
  #|       moonipmi [options] sel time utc-offset
  #|       moonipmi [options] sel aux-info mca|oem1|oem2
  #|       moonipmi [options] sel receiver get
  #|       moonipmi [-c] sel readraw <file>
  #|       moonipmi sel readraw --json|--json-with-source <file>
  #|       moonipmi sel ereadraw [--same-controller-and-batch <sdr-file>] <sel-file>
  #|       moonipmi sel compare-captures [--json] <before-file> <after-file>
  #|       moonipmi sel decode-entry <request-file> <reply-file> [raw]
  #|       moonipmi sel decode-entry-chain --same-log-and-batch [--raw] <request> <reply> [<request> <reply> ...]
  #|       moonipmi sel decode-info <info-reply>
  #|       moonipmi sel decode-time <time-reply> <utc-offset-reply>
  #|       moonipmi sel decode-allocation <reply-file>
  #|       moonipmi sel compare-entry-count --same-log-and-batch <info-reply> [<request> <reply> ...]
  #|       moonipmi [options] user summary [channel]
  #|       moonipmi [options] user list [channel]
  #|       moonipmi [options] channel getaccess <channel> [id]
  #|       moonipmi [options] channel info [channel]
  #|       moonipmi [options] channel payload-support <0..11|14|15>
  #|       moonipmi [options] channel payload-version <0..11|14|15> <ipmi|sol>
  #|       moonipmi [options] sol status
  #|       moonipmi [options] sol config <1..11|14> <enabled|buffering|retries|nonvolatile-bit-rate|volatile-bit-rate>
  #|       moonipmi [options] channel getciphers <ipmi|sol> [channel]
  #|       moonipmi [options] channel authcap <channel> <privilege>
  #|       moonipmi [options] dcmi discover
  #|       moonipmi [options] dcmi asset_tag
  #|       moonipmi [options] dcmi get_mc_id_string
  #|       moonipmi [options] dcmi power reading
  #|       moonipmi [options] dcmi power get_limit
  #|       moonipmi [options] dcmi get_temp_reading
  #|       moonipmi [options] session info active
  #|       moonipmi [options] session info all
  #|       moonipmi [options] session info id <uint32>
  #|       moonipmi [options] session info handle <uint32>
  #|       moonipmi [options] chassis policy list
  #|       moonipmi [options] chassis restart_cause
  #|       moonipmi [options] chassis bootparam get <0..7> [set-selector]
  #|       moonipmi [options] chassis bootmbox get block <nonnegative-short>
  #|LAN, MC, chassis, SDR/sensor, FRU/SEL, channel/user/access/session and DCMI reads plus explicit chassis power and identify controls; bmc aliases mc.
  #|LAN print, stats and alert reads can discover channels 1..13. LAN6 print takes an explicit channel 1..14 and a selector.
  #|  -H host       Single authorised BMC host or IP address (required)
  #|  -p port       UDP port (default 623)
  #|  -U username   User name (required, 1..16 UTF-8 bytes)
  #|  -E            IPMITOOL_PASSWORD, then IPMI_PASSWORD (required, 1..20 bytes)
  #|  -I lanplus    Only supported interface (default lanplus)
  #|  -C 17         Only supported cipher suite (default 17)
  #|  -L USER[+]    Fixed User privilege; RAKP role remains 0x02
  #|  -N seconds    Per-exchange timeout, 1..60 (default 2); multi-read LAN, SDR/sensor, FRU, SEL-list, user, channel-cipher, session-enumeration and DCMI-temperature acquisitions have a 10-second total
  #|  -R 1          One transport attempt per request
  #|  -c            Use CSV for sdr list full/compact/event, sdr elist, sdr type, sdr entity, sdr get (Full/Compact), sdr readraw, sensor reading, sel list/elist/get/readraw, user summary/list, channel getciphers and session info. Bare sdr list and sdr list all already print CSV.
  #|  -h / -V       This help / moonipmi version
  #|  IPMI_IANA_FILE  Optional override; otherwise user then configured system registry
  #|Options precede the command. Attached values and short flag clusters work.
  #|Password arguments, password files and interactive prompts are unsupported.
  #|Defaults, error text, packet validation and cleanup are not full ipmitool parity.
  #|

///|
fn password_from_environment() -> Bytes raise CliError {
  let password = match @env.get_env_var("IPMITOOL_PASSWORD") {
    Some(value) => value
    None =>
      match @env.get_env_var("IPMI_PASSWORD") {
        Some(value) => value
        None => raise CliError("-E requires IPMITOOL_PASSWORD or IPMI_PASSWORD")
      }
  }
  let bytes = @utf8.encode(password)
  guard bytes.length() >= 1 && bytes.length() <= 20 else {
    raise CliError("password must contain 1..20 UTF-8 bytes")
  }
  bytes
}

///|
async fn run_cli() -> Int32 {
  let args = @env.args()
  match invocation(args[1:].to_owned()) {
    Help => {
      @io.Writer::write(@stdio.stdout, usage)
      0
    }
    Version => {
      @io.Writer::write(@stdio.stdout, "moonipmi 0.2.0 (unreleased management CLI)\n")
      0
    }
    ReadSelCapture(path, csv~, json~) => {
      run_sel_readraw(path, csv, json~)
      0
    }
    ReadExtendedSelCapture(path, saved_sdr) => {
      run_sel_readraw(path, false, json=None, saved_sdr~)
      0
    }
    ReadSavedSelAllocation(reply) => {
      run_saved_sel_allocation(reply)
      0
    }
    ReadSavedSdrAllocation(reply) => {
      run_saved_sdr_allocation(reply)
      0
    }
    ReadSavedSelTime(clock, offset) => {
      run_saved_sel_time(clock, offset)
      0
    }
    ReadSavedRestartCause(reply) => {
      run_saved_restart_cause(reply)
      0
    }
    CompareSavedFirmware(before, after, as_json~) => {
      run_saved_firmware_comparison(before, after, as_json~)
      0
    }
    CompareSavedPohCounters(first, second, same_device_in_order~) => {
      run_saved_poh_comparison(first, second, same_device_in_order~)
      0
    }
    ReadSavedPohCounter(reply) => {
      run_saved_poh_counter(reply)
      0
    }
    ReadSavedChassisStatus(reply, full~) => {
      run_saved_chassis_status(reply, full~)
      0
    }
    ReadSavedSelInfo(reply) => {
      run_saved_sel_info(reply)
      0
    }
    CompareSavedSelCount(reply, paths) => {
      run_saved_sel_count(reply, paths)
      0
    }
    ReadSavedSelChain(paths, raw~) => {
      run_saved_sel_chain(paths, raw~)
      0
    }
    ReadSavedSelEntry(request, reply, raw~) => {
      run_saved_sel_entry(request, reply, raw~)
      0
    }
    CompareSelCaptures(before, after, as_json~) => {
      run_sel_compare_captures(before, after, as_json~)
      0
    }
    ReadSdrCapture(path, csv~) => {
      run_sdr_readraw(path, csv)
      0
    }
    ReadSdrBcdName(path) => {
      run_sdr_bcd_name(path)
      0
    }
    ReadSdrCompactSharing(path) => {
      run_sdr_compact_sharing(path)
      0
    }
    ReadSdrCalibration(path) => {
      run_sdr_calibration_decode(path)
      0
    }
    ReadSdrThresholdMetadata(path) => {
      run_sdr_threshold_metadata(path)
      0
    }
    ReadSavedSensorReading(sdr, request, reply) => {
      run_saved_sensor_reading(sdr, request, reply)
      0
    }
    ReadSavedSensorThresholds(sdr, request, reply) => {
      run_saved_sensor_thresholds(sdr, request, reply)
      0
    }
    ReadStoredSensorHysteresis(sdr) => {
      run_stored_sensor_hysteresis(sdr)
      0
    }
    ReadSavedSensorHysteresis(sdr, request, reply) => {
      run_saved_sensor_hysteresis(sdr, request, reply)
      0
    }
    ReadSavedSensorType(sdr, request, reply) => {
      run_saved_sensor_type(sdr, request, reply)
      0
    }
    ReadSavedSensorEventEnables(sdr, request, reply) => {
      run_saved_sensor_event_enables(sdr, request, reply)
      0
    }
    ReadSavedSensorEventStatus(sdr, request, reply) => {
      run_saved_sensor_event_status(sdr, request, reply)
      0
    }
    ReadSavedSensorReadingWithFactors(sdr, request, reply, factor_request, factor_reply) => {
      run_saved_sensor_reading(sdr, request, reply, factor_paths=Some((factor_request, factor_reply)))
      0
    }
    ReadDeviceSdrFragments(path) => {
      run_device_sdr_fragment_decode(path)
      0
    }
    ReadSavedDeviceSdrInfo(request, reply) => {
      run_saved_device_sdr_info(request, reply)
      0
    }
    CompareDeviceSdrInfo(before_request, before_reply, after_request, after_reply) => {
      run_device_sdr_info_comparison(before_request, before_reply, after_request, after_reply)
      0
    }
    CompareDeviceSdrCount(request, reply, paths) => {
      run_device_sdr_count(request, reply, paths)
      0
    }
    ReadDeviceSdrChain(paths) => {
      run_device_sdr_chain(paths)
      0
    }
    ReadRepositorySdrChain(paths, raw~) => {
      run_sdr_repository_chain(paths, raw~)
      0
    }
    ReadSavedRepositoryTime(reply) => {
      run_saved_sdr_repository_time(reply)
      0
    }
    ReadSavedRepositoryInfo(reply) => {
      run_saved_sdr_repository_info(reply)
      0
    }
    CompareRepositorySdrCount(reply, paths) => {
      run_sdr_repository_count(reply, paths)
      0
    }
    ReadRepositorySdrFragments(path, raw~) => {
      run_sdr_repository_fragment_decode(path, raw~)
      0
    }
    ReadLegacySdrChannel(path) => {
      run_sdr_legacy_channel_decode(path)
      0
    }
    CompareSdrCaptures(before, after, as_json~) => {
      run_sdr_compare_captures(before, after, as_json~)
      0
    }
    ReadFruImage(path, view) => {
      run_fru_decode(path, view)
      0
    }
    CompareFruImageLength(reply, image) => {
      run_fru_image_length_comparison(reply, image)
      0
    }
    ReadSavedFruAreaInfo(reply) => {
      run_saved_fru_area_info(reply)
      0
    }
    ReadSavedFruCapture(path, raw~) => {
      run_fru_read_capture(path, raw~)
      0
    }
    CompareFruIdentity(before, after, as_json~) => {
      run_fru_compare_identity(before, after, as_json~)
      0
    }
    InspectSavedFruSlot(sdr, sensor_request, sensor_reply, fru_request, fru_reply, image, as_json~) => {
      run_saved_fru_slot(sdr, sensor_request, sensor_reply, fru_request, fru_reply, image, as_json~)
      0
    }
    ReadHostCapabilities(kind, path) => {
      run_host_capability_decode(kind, path)
      0
    }
    ReadHostSpmi(path) => {
      run_host_spmi_decode(path)
      0
    }
    ReadHostSmbiosIpmi(path) => {
      run_host_smbios_ipmi_decode(path)
      0
    }
    CompareSavedHostDeclarations(spmi, smbios) => {
      run_host_declaration_compare(spmi, smbios)
      0
    }
    ReadHostDeviceId(kind, request_path, reply_path) => {
      run_host_device_id_decode(kind, request_path, reply_path)
      0
    }
    ReadHostMessageFlags(path) => {
      run_host_message_flags_decode(path)
      0
    }
    ReadHostInterfaceStatus(kind, path) => {
      run_saved_host_interface_status(kind, path)
      0
    }
    ReadSavedSsifSdr(request, reply) => {
      run_saved_ssif_sdr_record(request, reply)
      0
    }
    ReadSavedSelfTest(request, reply) => {
      run_saved_self_test(request, reply)
      0
    }
    ReadHostEventBuffer(path) => {
      run_host_event_buffer_decode(path)
      0
    }
    Read(options, command) => {
      let names = match command {
        BootParameter(b'\x07', _) | DeviceInfo => load_iana_names()
        _ => Map([])
      }
      let password = password_from_environment()
      let username = @utf8.encode(options.username)
      guard username.length() >= 1 && username.length() <= 16 else {
        raise CliError("username must contain 1..16 UTF-8 bytes")
      }
      let addr = @socket.Addr::resolve(options.host, port=options.port)
      let client = @ipmi.Client::connect(
        addr,
        username,
        password,
        timeout_ms=options.exchange_timeout_ms,
      )
      defer client.abort()
      let mut exit_code = 0
      match (command, options.channel) {
        (LanPrint, channel) => exit_code = run_lan_print(client, channel)
        (Lan6Print(field, channel), _) =>
          exit_code = run_lan6_print(client, field, channel)
        (Lan6RouterPolicy(channel), _) => run_lan6_router_policy(client, channel)
        (Lan6RouterSlots(channel), _) => run_lan6_router_slots(client, channel)
        (Lan6RouterPrefixStatus(channel, index), _) => run_lan6_router_prefix_status(client, channel, index)
        (Lan6RouterHopLimit(channel), _) => run_lan6_router_hop_limit(client, channel)
        (DeviceGuid(mode), _) => exit_code = run_guid(client, mode)
        (ControllerGuid, _) => run_controller_guid(client)
        (SystemInfo(name), _) => exit_code = run_system_info(client, name)
        (DeviceInfo, _) =>
          @io.Writer::write(@stdio.stdout,
            device_info_text(client.read(GetDeviceId).device_id(), names),
          )
        (BootParameter(parameter, selector), _) =>
          @io.Writer::write(@stdio.stdout,
            boot_parameter_text(
              client.boot_parameter(parameter, set_selector=selector),
              parameter,
              names~,
            ),
          )
        (RestartCause, _) =>
          @io.Writer::write(@stdio.stdout, restart_cause_text(client.restart_cause()))
        (PowerPolicies, _) =>
          @io.Writer::write(@stdio.stdout,
            power_policies_text(client.power_restore_policies()),
          )
        (PowerControl(action), _) =>
          exit_code = run_power_control(client, action)
        (PowerOnHours, _) => exit_code = run_poh(client)
        (Identify(argument), _) => exit_code = run_identify(client, argument)
        (SdrInfo, _) =>
          @io.Writer::write(@stdio.stdout, sdr_info_text(client.sdr_repository_info()))
        (SdrAllocation, _) => run_sdr_allocation(client)
        (SdrTimeGet, _) => run_sdr_time_get(client)
        (SdrDeviceInfo(scope), _) => run_device_sdr_info(client, scope)
        (SdrDeviceRecord(id), _) => run_device_sdr_record(client, id)
        (SdrDeviceDump(path), _) => exit_code = run_sdr_dump(client, path, device=true)
        (SdrRepositoryHeader(id), _) => run_sdr_repository_header(client, id)
        (SdrType(name), _) =>
          exit_code = run_sdr_type(client, name, csv=options.csv)
        (SdrEntity(selector), _) =>
          run_sdr_inventory(
            client,
            None,
            csv=options.csv,
            entity=Some(selector),
          )
        (SdrGet(name), _) => run_sdr_get(client, name, csv=options.csv)
        (SdrDump(path), _) => exit_code = run_sdr_dump(client, path)
        (SdrHysteresis(name), _) => run_sdr_hysteresis(client, name)
        (SdrEventEnables(name), _) => run_sdr_event_enables(client, name)
        (SdrEventStatus(name), _) => run_sdr_event_status(client, name)
        (SdrReportedType(name), _) => run_sdr_reported_type(client, name)
        (SdrFactors(name, value), _) => run_sdr_factors(client, name, value)
        (SdrDynamicValue(name), _) => run_sdr_dynamic_value(client, name)
        (SdrDynamicThresholds(name), _) =>
          run_sdr_dynamic_thresholds(client, name)
        (SdrThresholds(name), _) => run_sdr_thresholds(client, name)
        (SdrMetadataList(filter), _) =>
          run_sdr_metadata_list(client, filter, csv=options.csv)
        (SdrList(filter), _) =>
          run_sdr_list(
            client,
            filter,
            csv=options.csv || filter is All || filter is Sensors,
          )
        (SdrExtendedList(All), _) =>
          run_sdr_inventory(client, None, csv=options.csv)
        (SdrExtendedList(filter), _) =>
          run_sdr_list(client, filter, csv=options.csv, extended=true)
        (SensorList, _) => run_sensor_list(client)
        (SensorReading(names), _) =>
          exit_code = run_sensor_reading(client, names, csv=options.csv)
        (SensorGet(name), _) => run_sensor_get(client, name)
        (FruPrint(argument), _) => exit_code = run_fru_print(client, argument)
        (FruPrintAll, _) => exit_code = run_fru_print_all(client)
        (FruRead(id, path), _) => exit_code = run_fru_read(client, id, path)
        (FruAreaInfo(id), _) =>
          @io.Writer::write(@stdio.stdout, fru_area_info_text(id, client.fru_info(id)))
        (FruRetryBusy(id), _) =>
          @io.Writer::write(@stdio.stdout,
            fru_print_text(client.fru_inventory_with_busy_retry(id)),
          )
        (FruPower(id), _) => run_fru_power(client, id)
        (FruRails(id), _) => run_fru_rails(client, id)
        (SelInfo, _) => run_sel_info(client)
        (SelList(selection, extended~), _) =>
          run_sel_list(client, selection, options.csv, extended~)
        (SelGet(id), _) =>
          @io.Writer::write(@stdio.stdout, sel_get_text(client.sel_record(id), options.csv))
        (SelWriteRaw(path), _) => exit_code = run_sel_writeraw(client, path)
        (SelTimeGet, _) =>
          @io.Writer::write(@stdio.stdout,
            boot_timestamp(client.sel_clock_time(), context="SEL clock") + b"\n",
          )
        (SelTimeUtcOffset, _) => run_sel_time_utc_offset(client)
        (SelAuxiliaryInfo(log), _) =>
          @io.Writer::write(@stdio.stdout,
            sel_auxiliary_status_text(client.sel_auxiliary_status(log)),
          )
        (SelEventReceiver, _) =>
          @io.Writer::write(@stdio.stdout,
            sel_event_receiver_text(client.reported_event_receiver()),
          )
        (UserSummary(channel), _) =>
          run_user_summary(client, channel, options.csv)
        (UserList(channel), _) => run_user_list(client, channel, options.csv)
        (ChannelGetAccess(channel, user_id), _) =>
          run_channel_getaccess(client, channel, user_id)
        (ChannelInfo(channel), _) => run_channel_info(client, channel)
        (ChannelPayloadSupport(channel), _) =>
          @io.Writer::write(@stdio.stdout, channel_payload_support_text(channel, client.channel_payload_support(channel)))
        (ChannelPayloadVersion(channel, payload), _) =>
          @io.Writer::write(@stdio.stdout,
            channel_payload_version_text(channel, payload, client.channel_payload_version(channel, payload)),
          )
        (ChannelGetCiphers(payload, channel), _) =>
          run_channel_getciphers(client, payload, channel, options.csv)
        (SolStatus, _) => run_sol_status(client)
        (SolConfiguration(channel, field), _) => run_sol_config(client, channel, field)
        (ChannelAuthCapabilities(channel, privilege), _) =>
          run_authcap(client, channel, privilege)
        (DcmiDiscover, _) => run_dcmi_discover(client)
        (DcmiAssetTag, _) => run_dcmi_asset_tag(client)
        (DcmiControllerId, _) => run_dcmi_controller_id(client)
        (DcmiPowerReading, _) => run_dcmi_power_reading(client)
        (DcmiPowerLimit, _) => run_dcmi_power_limit(client)
        (DcmiGetTempReading, _) => run_dcmi_get_temp_reading(client)
        (SessionAll, _) => run_session_all(client, options.csv)
        (SessionActive, _) =>
          run_session_active(
            client,
            @ipmi.SessionSelector::Current,
            options.csv,
          )
        (SessionId(id), _) =>
          run_session_active(client, @ipmi.SessionSelector::Id(id), options.csv)
        (SessionHandle(handle), _) =>
          run_session_active(
            client,
            @ipmi.SessionSelector::Handle((handle & 255).reinterpret_as_int()),
            options.csv,
          )
        (ChassisCapabilities, _) =>
          @io.Writer::write(@stdio.stdout, chassis_capabilities_text(client.chassis_capabilities()))
        (ChassisStatus(power_only~), _) =>
          @io.Writer::write(@stdio.stdout,
            chassis_text(
              client.read(GetChassisStatus).chassis_status(),
              power_only~,
            ),
          )
        (SelfTest(chassis~), _) => {
          let (text, status) = selftest_text(client.self_test(), chassis~)
          @io.Writer::write(@stdio.stdout, text)
          exit_code = status
        }
        (Enables, _) =>
          @io.Writer::write(@stdio.stdout, enables_text(client.global_enables()))
        (Watchdog, _) =>
          @io.Writer::write(@stdio.stdout, watchdog_text(client.watchdog_timer()))
        (ReportedAcpiPowerState, _) =>
          @io.Writer::write(@stdio.stdout,
            mc_acpi_state_text(client.reported_acpi_power_state()),
          )
        (Statistics, Some(channel)) =>
          @io.Writer::write(@stdio.stdout, statistics_text(client.lan_statistics(channel)))
        (Statistics, None) => {
          let (_, result) = client.lan_statistics_auto()
          @io.Writer::write(@stdio.stdout, statistics_text(result))
        }
        (Alerts(Some(destination)), Some(channel)) =>
          @io.Writer::write(@stdio.stdout,
            alert_text(client.lan_alert_destination(channel, destination)),
          )
        (Alerts(_), channel) => {
          let alerts = match channel {
            Some(channel) => client.lan_alerts(channel)
            None => {
              let (_, result) = client.lan_alerts_auto()
              result
            }
          }
          let (output, errors) = alerts_text(alerts)
          @io.Writer::write(@stdio.stdout, output)
          @io.Writer::write(@stdio.stderr, errors)
        }
      }
      client.close()
      exit_code
    }
  }
}

///|
async fn main {
  let result = Ok(run_cli()) catch { error => Err(error) }
  match result {
    Ok(code) => if code != 0 { @env.exit(code) }
    Err(error) => {
      let message = match error {
        CliError(message) | @ipmi.ProtocolError(message) => message
        _ => "operation did not complete"
      }
      @io.Writer::write(@stdio.stderr, "moonipmi: \{message}\n")
      @env.exit(1)
    }
  }
}
