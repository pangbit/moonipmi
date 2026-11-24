"""Link an in-memory frontend to the already built ipmitool 1.8.19 reference."""
from pathlib import Path
import shlex
import subprocess
import sys
from types import SimpleNamespace


def blob(data):
    literal = "".join(f"\\x{byte:02x}" for byte in data)
    return f'{{(const uint8_t *)"{literal}", {len(data)}}}'


def build_reference(profile, work, fixture, info):
    example = Path(__file__).resolve().parent
    sys.path.insert(0, str(example.parents[1] / "tools"))
    from reference_profile import resolve

    _, evidence = resolve(SimpleNamespace(reference_profile=profile))
    if evidence["source_commit"] != fixture["reference_commit"]:
        raise SystemExit("The reference profile and the recorded snapshot version differ.")
    source = profile.resolve().parent / "source"
    records = [blob(bytes.fromhex(row)) for row in fixture["sdr_records"]]
    snapshots = []
    for snapshot in fixture["snapshots"].values():
        reading = blob(bytes.fromhex(snapshot["sensor_reading"]))
        fru = blob(bytes.fromhex(snapshot["fru_image"] or ""))
        snapshots.append(f"{{{reading}, {fru}, {snapshot['fru_info_completion']}}}")
    (work / "replacement_data.h").write_text(
        "static const struct blob device_id = " + blob(bytes.fromhex(fixture["device_id"])) + ";\n"
        "static const struct blob repo_info = " + blob(info) + ";\n"
        "static const struct blob records[] = {" + ",\n".join(records) + "};\n"
        "static const struct snapshot snapshots[] = {" + ",\n".join(snapshots) + "};\n"
    )
    libraries = [source / "lib/.libs/libipmitool.a", source / "src/plugins/.libs/libintf.a"]
    for plugin in ("lan", "lanplus", "serial"):
        libraries.append(source / f"src/plugins/{plugin}/.libs/libintf_{plugin}.a")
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
    return binary
