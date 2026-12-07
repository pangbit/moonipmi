"""Link an in-memory frontend to the already built ipmitool 1.8.19 reference."""
from pathlib import Path
import shlex
import subprocess
import sys
from types import SimpleNamespace


def blob(data):
    literal = "".join(f"\\x{byte:02x}" for byte in data)
    return f'{{(const uint8_t *)"{literal}", {len(data)}}}'


def build_reference(profile, work, fixture, info, *, require_bound_archives=False, evidence_out=None):
    example = Path(__file__).resolve().parent
    sys.path.insert(0, str(example.parents[1] / "tools"))
    from reference_profile import resolve
    from reference_build import STATIC_ARCHIVES, sha256

    _, evidence = resolve(SimpleNamespace(reference_profile=profile))
    if evidence["source_commit"] != fixture["reference_commit"]:
        raise SystemExit("The reference profile and the recorded snapshot version differ.")
    base = profile.resolve().parent
    source = base / "source"
    if require_bound_archives and "static_archives" not in evidence:
        raise SystemExit("Build a new reference profile with hash-bound static archives.")
    records = [blob(bytes.fromhex(row)) for row in fixture["sdr_records"]]
    sel = blob(b"".join(bytes.fromhex(row) for row in fixture.get("sel_records", [])))
    chassis = blob(bytes.fromhex(fixture.get("chassis_status", "")))
    snapshots = []
    for snapshot in fixture["snapshots"].values():
        reading = blob(bytes.fromhex(snapshot["sensor_reading"]))
        fru = blob(bytes.fromhex(snapshot["fru_image"] or ""))
        access = int(snapshot.get("fru_word_access", False))
        read_limit = int(snapshot.get("fru_read_limit", 0))
        snapshots.append(f"{{{reading}, {fru}, {snapshot['fru_info_completion']}, {access}, {read_limit}}}")
    sensor_list_readings = []
    for number, data, *status in fixture.get("sensor_list_readings", []):
        completion, = status or [0]
        sensor_list_readings.append(f"{{{number}, {completion}, {blob(bytes.fromhex(data))}}}")
    (work / "replacement_data.h").write_text(
        "static const struct blob device_id = " + blob(bytes.fromhex(fixture["device_id"])) + ";\n"
        "static const struct blob repo_info = " + blob(info) + ";\n"
        "static const struct blob records[] = {" + ",\n".join(records) + "};\n"
        "static const struct blob saved_sel = " + sel + ";\n"
        "static const struct blob saved_chassis_status = " + chassis + ";\n"
        "static const struct snapshot snapshots[] = {" + ",\n".join(snapshots) + "};\n"
        "static const struct fixture_reading sensor_list_readings[] = {" + ",\n".join(sensor_list_readings) + "};\n"
    )
    libraries = [base / name for name in STATIC_ARCHIVES]
    flags = shlex.split(subprocess.check_output(["pkg-config", "--libs", "libcrypto"], text=True))
    compiler_flags = ["-Wno-pragma-pack"] if sys.platform == "darwin" else []
    if sys.platform == "darwin":
        link = [*libraries, "-Wl,-dead_strip"]
    else:
        link = ["-Wl,--start-group", *libraries, "-Wl,--end-group"]
    binary = work / "ipmitool-replay"
    subprocess.run(["cc", "-std=gnu11", *compiler_flags, "-DHAVE_CONFIG_H", "-I", work, "-I", source,
                    "-I", source / "include", example / "reference.c", *link,
                    *flags, "-lm", "-o", binary], check=True)
    if require_bound_archives and {name: sha256(base / name) for name in STATIC_ARCHIVES} != evidence["static_archives"]:
        raise SystemExit("A static reference archive changed during adapter linking.")
    if evidence_out is not None:
        evidence_out.update(evidence)
        evidence_out["adapter_sha256"] = sha256(binary)
    return binary
