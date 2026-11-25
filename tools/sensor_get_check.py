"""Check the one-name analog and discrete sensor get path in memory."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
COMMAND = "sensor get"
NAME = "Outlet Temp"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = next(data for text in fixtures["get-full"]["sdr_records"]
                if (data := bytes.fromhex(text))[3] == 1 and data.endswith(NAME.encode()))
    compact = next(data for text in fixtures["get-drive-slot"]["sdr_records"]
                   if (data := bytes.fromhex(text))[3] == 2)
    presence = next(data for text in fixtures["get-original"]["sdr_records"]
                    if (data := bytes.fromhex(text))[3] == 2 and data.endswith(b"PSU 1 presence"))
    generic_presence = presence[:13] + b"\x08" + presence[14:]
    shared_presence = presence[:23] + bytes([(presence[23] & 0xf0) | 2]) + presence[24:]
    foreign_presence = presence[:5] + b"\x22" + presence[6:]
    reserved_presence = presence[:7] + b"\xff" + presence[8:]
    def named_compact(entity, sensor_type, name):
        data = bytearray(presence[:32])
        data[8], data[12], data[31] = entity, sensor_type, 0xc0 + len(name)
        data[4] = len(data) - 5 + len(name)
        return bytes(data) + name

    memory_name = b"Memory Health"
    memory_record = named_compact(8, 0x0c, memory_name)
    unit_name = b"Power Domain"
    unit_record = named_compact(0x13, 0x09, unit_name)
    firmware_name = b"Boot Progress"
    firmware_record = named_compact(7, 0x0f, firmware_name)
    log_name = b"Event Log"
    log_record = named_compact(0x21, 0x10, log_name)
    system_name = b"System Event"
    system_record = named_compact(7, 0x12, system_name)
    interrupt_name = b"Bus Interrupt"
    interrupt_record = named_compact(7, 0x13, interrupt_name)
    switch_name = b"Service Switch"
    switch_record = named_compact(0x0a, 0x14, switch_name)
    cable_name = b"Interconnect"
    cable_record = named_compact(7, 0x1b, cable_name)
    alert_name = b"Platform Alert"
    alert_record = named_compact(7, 0x24, alert_name)
    heartbeat_name = b"LAN Heartbeat"
    heartbeat_record = named_compact(7, 0x27, heartbeat_name)
    battery_name = b"Battery Status"
    battery_record = named_compact(0x0a, 0x29, battery_name)
    chipset_name = b"Chipset Status"
    chipset_record = named_compact(7, 0x19, chipset_name)
    boot_name = b"Boot Status"
    boot_record = named_compact(7, 0x1d, boot_name)
    os_stop_name = b"OS Stop"
    os_stop_record = named_compact(7, 0x20, os_stop_name)
    slot_name = b"Slot Status"
    slot_record = named_compact(0x1e, 0x21, slot_name)
    acpi_name = b"System ACPI"
    acpi_record = named_compact(7, 0x22, acpi_name)
    watchdog_name = b"Watchdog Status"
    watchdog_record = named_compact(7, 0x23, watchdog_name)
    health_name = b"Mgmt Health"
    health_record = named_compact(0x2e, 0x28, health_name)
    fru_state_name = b"FRU State"
    fru_state_record = named_compact(0x0a, 0x2c, fru_state_name)
    version_name = b"Version Change"
    version_record = named_compact(7, 0x2b, version_name)
    padded_name = b"Padded Status"
    padded_record = bytearray(named_compact(0x0a, 0x2c, padded_name))
    padded_record.extend(bytes(16 - len(padded_name)))
    padded_record[4] = len(padded_record) - 5
    leading_metadata = [bytes.fromhex(row) for row in fixtures["named-metadata-first"]["sdr_records"]]

    def declared(access, *, owner=0x20, record_id=None, number=0x42, unit=None):
        data = bytearray(full)
        data[5], data[7] = owner, number
        data[11] = (data[11] & ~0x0c) | (access << 2)
        data[18] = 0x3f
        data[36:42] = b"\xff\xa0\x70\x31\x12\x00"
        if unit is not None:
            data[21] = unit
        if record_id is not None:
            data[:2] = record_id.to_bytes(2, "little")
        return bytes(data)

    value = (0, b"\x7d\xc0\x00\x00")
    queried = (0, b"\x15\x13\x25\x37\x49\x5b\x6d")
    cases = {
        "fixed": ([declared(3)], value, None, NAME),
        "queried": ([declared(1)], value, queried, NAME),
        "not-advertised": ([declared(0)], value, None, NAME),
        "unavailable": ([declared(1)], (0, b"\x7d\xe0\x00\x00"), queried, NAME),
        "missing-status": ([declared(0)], (0, b"\x7d\xc0"), None, NAME),
        "standard-pressure-unit": ([declared(0, unit=14)], value, None, NAME),
        "standard-counter-unit": ([declared(0, unit=85)], value, None, NAME),
        "duplicate": ([declared(3), declared(1, record_id=0x20, number=0x55)], value, None, NAME),
        "get-failed": ([declared(1)], (0xc1, b""), None, NAME),
        "get-short": ([declared(1)], (0, b"\x7d"), None, NAME),
        "threshold-failed": ([declared(1)], value, (0xc1, b""), NAME),
        "threshold-short": ([declared(1)], value, (0, b"\x00"), NAME),
        "foreign": ([declared(1, owner=0x22)], None, None, NAME),
        "metadata-first": (leading_metadata, None, None, NAME),
        "missing": ([declared(3)], None, None, "outlet temp"),
        "compact-drive": ([compact], (0, b"\xa5\xc0\x03\x00"), None, "Bay 1 drive"),
        "compact-present": ([presence], (0, b"\x00\xc0\x01"), None, "PSU 1 presence"),
        "compact-absent": ([presence], (0, b"\x00\xc0\x02"), None, "PSU 1 presence"),
        "compact-entity-disabled": ([presence], (0, b"\x00\xc0\x04"), None, "PSU 1 presence"),
        "compact-conflict": ([presence], (0, b"\x00\xc0\x03"), None, "PSU 1 presence"),
        "compact-unavailable": ([presence], (0, b"\x00\xe0\x02"), None, "PSU 1 presence"),
        "compact-no-status": ([presence], (0, b"\x00\xc0"), None, "PSU 1 presence"),
        "compact-unknown-mask": ([presence], (0, b"\x00\xc0\x09"), None, "PSU 1 presence"),
        "compact-generic": ([generic_presence], (0, b"\x00\xc0\x02"), None, "PSU 1 presence"),
        "compact-shared": ([shared_presence], None, None, "PSU 1 presence"),
        "compact-foreign": ([foreign_presence], None, None, "PSU 1 presence"),
        "compact-reserved": ([reserved_presence], None, None, "PSU 1 presence"),
        "full-reserved": ([declared(1, number=0xff)], None, None, NAME),
        "compact-memory": ([memory_record], (0, b"\x00\xc0\x01\x04"), None, memory_name.decode()),
        "compact-memory-reserved": ([memory_record], (0, b"\x00\xc0\x01\x0c"), None, memory_name.decode()),
        "compact-power-unit": ([unit_record], (0, b"\x00\xc0\x11\x00"), None, unit_name.decode()),
        "compact-power-unit-reserved": ([unit_record], (0, b"\x00\xc0\x11\x01"), None, unit_name.decode()),
        "compact-firmware": ([firmware_record], (0, b"\x00\xc0\x04"), None, firmware_name.decode()),
        "compact-firmware-reserved": ([firmware_record], (0, b"\x00\xc0\x0c"), None, firmware_name.decode()),
        "compact-event-log": ([log_record], (0, b"\x00\xc0\x04"), None, log_name.decode()),
        "compact-system-event": ([system_record], (0, b"\x00\xc0\x30"), None, system_name.decode()),
        "compact-system-event-reserved": ([system_record], (0, b"\x00\xc0\xa0"), None, system_name.decode()),
        "compact-interrupt": ([interrupt_record], (0, b"\x00\xc0\x80\x09"), None, interrupt_name.decode()),
        "compact-interrupt-reserved": ([interrupt_record], (0, b"\x00\xc0\x80\x10"), None, interrupt_name.decode()),
        "compact-service-switch": ([switch_record], (0, b"\x00\xc0\x18"), None, switch_name.decode()),
        "compact-interconnect": ([cable_record], (0, b"\x00\xc0\x03"), None, cable_name.decode()),
        "compact-platform-alert": ([alert_record], (0, b"\x00\xc0\x0c"), None, alert_name.decode()),
        "compact-lan-heartbeat": ([heartbeat_record], (0, b"\x00\xc0\x03"), None, heartbeat_name.decode()),
        "compact-battery": ([battery_record], (0, b"\x00\xc0\x07"), None, battery_name.decode()),
        "compact-chipset": ([chipset_record], (0, b"\x00\xc0\x03"), None, chipset_name.decode()),
        "compact-boot-status": ([boot_record], (0, b"\x00\xc0\x08"), None, boot_name.decode()),
        "compact-boot-status-reserved": ([boot_record], (0, b"\x00\xc0\x08\x01"), None, boot_name.decode()),
        "compact-os-stop": ([os_stop_record], (0, b"\x00\xc0\x0c"), None, os_stop_name.decode()),
        "compact-os-stop-reserved": ([os_stop_record], (0, b"\x00\xc0\x44"), None, os_stop_name.decode()),
        "compact-generic-slot": ([slot_record], (0, b"\x00\xc0\x04\x02"), None, slot_name.decode()),
        "compact-generic-slot-reserved": ([slot_record], (0, b"\x00\xc0\x04\x04"), None, slot_name.decode()),
        "compact-system-acpi": ([acpi_record], (0, b"\x00\xc0\x20\x40"), None, acpi_name.decode()),
        "compact-system-acpi-reserved": ([acpi_record], (0, b"\x00\xc0\x20\x20"), None, acpi_name.decode()),
        "compact-watchdog": ([watchdog_record], (0, b"\x00\xc0\x02\x01"), None, watchdog_name.decode()),
        "compact-management-health": ([health_record], (0, b"\x00\xc0\x0c"), None, health_name.decode()),
        "compact-management-reserved": ([health_record], (0, b"\x00\xc0\x44"), None, health_name.decode()),
        "compact-fru-state": ([fru_state_record], (0, b"\x00\xc0\x88"), None, fru_state_name.decode()),
        "compact-fru-state-reserved": ([fru_state_record], (0, b"\x00\xc0\x08\x01"), None, fru_state_name.decode()),
        "compact-version-change": ([version_record], (0, b"\x00\xc0\x42"), None, version_name.decode()),
        "compact-version-change-reserved": ([version_record], (0, b"\x00\xc0\x40\x01"), None, version_name.decode()),
        "compact-fixed-name": ([bytes(padded_record)], (0, b"\x00\xc0\x10"), None, padded_name.decode()),
    }

    def exchanges(_fixture, snapshot, _command):
        records, reading, threshold, _name = cases[snapshot["state"]]
        yield from replay.repository_reads(records)
        if reading is not None:
            code, data = reading
            yield 4, 0x2d, bytes([records[0][7]]), code, data
        if threshold is not None:
            code, data = threshold
            yield 4, 0x27, b"\x42", code, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sensor-get-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state):
            name = cases[state][3]
            return subprocess.run(
                [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *COMMAND.split(), name],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                     "PSU_REPLAY": state + "/" + COMMAND},
                capture_output=True, text=True, timeout=12,
            )

        labels = ("Lower noncritical", "Lower critical", "Lower nonrecoverable",
                  "Upper noncritical", "Upper critical", "Upper nonrecoverable")
        prefix = (
            "Sensor ID              : Outlet Temp (0x42)\n"
            " Entity ID             : 10.1 (Power Supply)\n"
            " Sensor Type (Threshold)  : Temperature (0x01)\n"
        )
        fixed = ("0x00", "0x12", "0x31", "0x70", "0xa0", "0xff")
        absent = "not reported"
        current = ("0x13", absent, "0x37", absent, "0x5b", absent)
        normal = "12.500 (+/- 0) degrees C"
        for state, rendered, status, source, values in (
            ("fixed", normal, "ok", "fixed SDR", fixed),
            ("queried", normal, "ok", "sensor read", current),
            ("not-advertised", normal, "ok", None, None),
            ("unavailable", "No Reading", "Not Available", "sensor read", current),
            ("missing-status", normal, "Not Available", None, None),
            ("standard-pressure-unit", "12.500 (+/- 0) kPa", "ok", None, None),
            ("standard-counter-unit", "12.500 (+/- 0) packets", "ok", None, None),
            ("duplicate", normal, "ok", "fixed SDR", fixed),
        ):
            want = prefix + f" Sensor Reading        : {rendered}\n Status                : {status}\n\n"
            if source is None:
                want += f"Sensor {NAME}: thresholds not advertised\n"
            else:
                want += f"Sensor {NAME}: thresholds (raw bytes from {source})\n"
                want += "".join(f"  {label:21}: {raw}\n" for label, raw in zip(labels, values))
            result = run(state)
            if (result.returncode, result.stdout, result.stderr) != (0, want, ""):
                raise SystemExit(str(result))
        for state, message in (
            ("get-failed", "Get Sensor Reading failed (completion code 193)"),
            ("get-short", "Get Sensor Reading payload must contain 2..4 bytes"),
            ("threshold-failed", "Get Sensor Thresholds failed (completion code 193)"),
            ("threshold-short", "Get Sensor Thresholds payload must contain 7 bytes"),
            ("foreign", "unsupported sensor owner/channel/LUN"),
            ("metadata-first", "sensor get requires a local Full analog threshold or Compact discrete sensor"),
            ("missing", "Unable to find sensor id"),
            ("compact-shared", "shared Compact Sensor expansion is not implemented"),
            ("compact-foreign", "unsupported sensor owner/channel/LUN"),
            ("compact-reserved", "reserved sensor number"),
            ("full-reserved", "reserved sensor number"),
        ):
            result = run(state)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
        drive = run("compact-drive")
        want_drive = "".join(fixtures["get-drive-slot"]["commands"]['sdr get "Bay 1 drive"']["stdout"])
        if (drive.returncode, drive.stdout, drive.stderr) != (0, want_drive, ""):
            raise SystemExit(str(drive))
        for state, text in (
            ("compact-present", "Present"),
            ("compact-absent", "Absent"),
            ("compact-entity-disabled", "Entity disabled (reported present)"),
            ("compact-conflict", "Unknown (conflicting states 0x3)"),
            ("compact-unavailable", "Unknown (reading unavailable)"),
            ("compact-no-status", "Unknown (no status bytes)"),
            ("compact-unknown-mask", "Unknown (unrecognized mask 0x9)"),
            ("compact-generic", "Present"),
        ):
            result = run(state)
            marks = [line for line in result.stdout.splitlines() if line.startswith("Entity Presence:")]
            if (result.returncode, result.stderr, marks) != (0, "", [f"Entity Presence: {text}"]):
                raise SystemExit(str(result))
        for state, expected in (
            ("compact-memory", ("[Correctable memory error (ECC or other)]", "[Memory critical overtemperature]")),
            ("compact-memory-reserved", ("[0xc01]",)),
            ("compact-power-unit", ("[Power unit powered off or down]", "[Power unit input lost]")),
            ("compact-power-unit-reserved", ("[0x111]",)),
            ("compact-firmware", ("[Firmware progress]",)),
            ("compact-firmware-reserved", ("[0xc]",)),
            ("compact-event-log", ("[Event log reset or cleared]",)),
            ("compact-system-event", ("[Platform event filtering prepared an action; outcome unknown]",
                                      "[Timestamp clock synchronization marker]")),
            ("compact-system-event-reserved", ("[0xa0]",)),
            ("compact-interrupt", ("[Correctable bus error]", "[Uncorrectable bus error]",
                                   "[Bus running in a degraded state]")),
            ("compact-interrupt-reserved", ("[0x1080]",)),
            ("compact-service-switch", ("[FRU latch open]", "[FRU service requested]")),
            ("compact-interconnect", ("[Cable or interconnect connected]", "[Cable or interconnect configuration error]")),
            ("compact-platform-alert", ("[Platform Event Trap generated (PET)]", "[Platform generated an OEM SNMP trap]")),
            ("compact-lan-heartbeat", ("[LAN heartbeat loss reported]", "[LAN heartbeat reported]")),
            ("compact-battery", ("[Low battery (predictive failure)]", "[Battery failure]",
                                 "[Battery presence detected]")),
            ("compact-chipset", ("[Chipset did not respond to a power-state request]", "[Chipset thermal trip]")),
            ("compact-boot-status", ("[User requested network boot (PXE)]",)),
            ("compact-boot-status-reserved", ("[0x108]",)),
            ("compact-os-stop", ("[Graceful OS stop; system stayed powered]", "[Graceful shutdown by the OS]")),
            ("compact-os-stop-reserved", ("[0x44]",)),
            ("compact-generic-slot", ("[Device installed or attached to slot]", "[Slot holds a spare device]")),
            ("compact-generic-slot-reserved", ("[0x404]",)),
            ("compact-system-acpi", ("[System ACPI S5/G2 soft-off]", "[System ACPI state reported as unknown]")),
            ("compact-system-acpi-reserved", ("[0x2020]",)),
            ("compact-watchdog", ("[Watchdog hard reset reported]", "[Watchdog timer interrupt reported]")),
            ("compact-management-health", ("[Management controller intentionally offline]", "[Management controller unavailable due to an error]")),
            ("compact-management-reserved", ("[0x44]",)),
            ("compact-fru-state", ("[FRU activation in progress]", "[FRU communication lost]")),
            ("compact-fru-state-reserved", ("[0x108]",)),
            ("compact-version-change", ("[Firmware or software change detected]", "[Hardware change result reported]")),
            ("compact-version-change-reserved", ("[0x140]",)),
            ("compact-fixed-name", ("[FRU active]",)),
        ):
            result = run(state)
            labels = tuple(line.strip() for line in result.stdout.splitlines() if line.strip().startswith("["))
            if (result.returncode, result.stderr, labels) != (0, "", expected) or "Entity Presence:" in result.stdout:
                raise SystemExit(str(result))
    print("Passed 61 in-memory native sensor get cases; no new route or writes.")


if __name__ == "__main__":
    main()
