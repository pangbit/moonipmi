"""Build the saved-inventory SDK demo and exercise the real offline CLI."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile

from replay_saved_inventory import SCENARIOS, SCENARIO_RESULT_SCHEMA

EXAMPLE = Path(__file__).resolve().parent
ROOT = EXAMPLE.parents[1]
CAPTURE_CHECKS = (
    ("fru_files", "Verify saved FRU inventories and declarations.", "tools/fru_file_check.py"),
    ("fru_power_input", "Verify saved power supply input ratings.", "tools/fru_power_input_check.py"),
    ("fru_rail_voltage", "Verify saved DC rail voltage fields.", "tools/fru_rail_voltage_check.py"),
    ("sdr_files", "Verify saved SDR records.", "tools/sdr_file_check.py"),
    ("sel_files", "Verify saved SEL records.", "tools/sel_readraw_check.py"),
    ("host_files", "Verify saved host replies.", "tools/host_capabilities_file_check.py"),
)


def source_state():
    if not (ROOT / ".git").exists():
        return None
    if not shutil.which("git"):
        raise SystemExit("Git is required to identify this source checkout.")
    env = {**os.environ, "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_LAZY_FETCH": "1"}

    def git(*args):
        return subprocess.check_output(["git", "-c", "core.fsmonitor=false", *args],
                                       cwd=ROOT, env=env, timeout=15)

    if Path(os.fsdecode(git("rev-parse", "--show-toplevel").rstrip(b"\n"))).resolve() != ROOT:
        raise SystemExit("Git did not identify this source checkout.")
    files = git("ls-files", "-v", "-z").split(b"\x00")
    if any(row.startswith(b"S ") or row[:1].islower() for row in files):
        raise SystemExit("Git has skip-worktree or assume-unchanged entries; cannot verify exact source here.")
    return (git("rev-parse", "--verify", "HEAD").decode("ascii").strip(),
            git("status", "--porcelain=v1", "--untracked-files=all"))


def file_sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def evidence_destination(path):
    """Validate before building; the final mkdir also prevents overwrites."""
    if not path.name or path.name == "..":
        raise SystemExit("Choose a new evidence directory with an existing parent.")
    dest = path.parent.resolve(strict=True) / path.name
    if dest.exists() or dest.is_symlink():
        raise SystemExit("Choose a new evidence directory; no existing files will be overwritten.")
    if ROOT in dest.parents and ROOT / "_build" not in dest.parents:
        raise SystemExit("Keep evidence outside the source checkout or below its ignored _build directory.")
    return dest


def keep_evidence(destination, sdk, cli, receipt):
    destination.mkdir(mode=0o700)
    for original, key in ((sdk, "sdk_archive"), (cli, "native_cli")):
        saved = destination / original.name
        with original.open("rb") as source, saved.open("xb") as output:
            shutil.copyfileobj(source, output)
        shutil.copymode(original, saved)
        if file_sha256(saved) != receipt[key]["sha256"]:
            raise SystemExit("The retained artifact differs from the checked artifact; no receipt was written.")
    with (destination / "receipt.json").open("x", encoding="utf-8") as output:
        output.write(receipt_json_text(receipt))


def receipt_json_text(receipt):
    return json.dumps(receipt, indent=2, sort_keys=True) + "\n"


def regular_evidence_file(path, max_size):
    if path.is_symlink() or not path.is_file() or path.stat().st_size > max_size:
        raise SystemExit(f"Expected a bounded regular file for {path.name}.")
    return path


def verify_evidence(directory, expected):
    """Verify local receipt contents and file digests, not who ran the checks."""
    if not isinstance(expected, str) or not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", expected):
        raise SystemExit("Provide the full lowercase Git object ID expected in the receipt.")
    manifest = regular_evidence_file(directory / "receipt.json", 65536)
    try:
        receipt = json.loads(manifest.read_text(encoding="utf-8"))
    except ValueError:
        raise SystemExit("The retained receipt is not valid UTF-8 JSON.") from None
    if not isinstance(receipt, dict):
        raise SystemExit("The retained receipt is not a JSON object.")
    source = receipt.get("source")
    if (receipt.get("schema") != "moonipmi.offline-verification/v1" or
            receipt.get("scope") != "offline_synthetic_only" or
            not isinstance(source, dict) or
            source.get("kind") != "clean_commit" or
            any(source.get(key) != expected for key in ("head", "exact_commit", "required_commit"))):
        raise SystemExit("The receipt does not describe the requested exact clean commit.")
    scenarios = [{"id": name, "status": "passed"} for name, _ in SCENARIOS]
    if receipt.get("inventory_scenarios") != scenarios:
        raise SystemExit("The receipt does not list the three expected inventory verdicts.")
    for key, filename, size in (
        ("sdk_archive", r"pangbit-moonipmi-[0-9][0-9A-Za-z.+-]*\.zip", 512 * 1024 * 1024),
        ("native_cli", r"moonipmi\.exe", 64 * 1024 * 1024),
    ):
        member = receipt.get(key)
        if (not isinstance(member, dict) or not isinstance(member.get("filename"), str) or
                not re.fullmatch(filename, member["filename"]) or not isinstance(member.get("sha256"), str) or
                not re.fullmatch(r"[0-9a-f]{64}", member["sha256"])):
            raise SystemExit(f"Invalid retained {key} filename or digest.")
        path = regular_evidence_file(directory / member["filename"], size)
        if file_sha256(path) != member["sha256"]:
            raise SystemExit(f"Retained {key} bytes do not match the receipt.")
    return receipt


def moon_version_fields(output):
    """Permit only an ordinary version and commit abbreviation, not paths."""
    first_line = output.lstrip().partition("\n")[0]
    match = re.fullmatch(
        r"moon ([0-9][0-9A-Za-z.+-]*)(?: \(([0-9a-f]{7,64})(?: [0-9]{4}-[0-9]{2}-[0-9]{2})?\))?",
        first_line.strip(),
    )
    if match is None:
        return {"version": None, "revision": None}
    return {"version": match[1], "revision": match[2]}


def moonc_version_field(output):
    """Keep the compiler's version, including prerelease and build metadata."""
    for line in output.splitlines():
        match = re.fullmatch(
            r"moonc (v[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?)"
            r"(?: \([0-9]{4}-[0-9]{2}-[0-9]{2}\))?", line.strip(),
        )
        if match is not None:
            return match[1]
    return None


def toolchain_metadata(env):
    try:
        moon = subprocess.check_output(["moon", "version", "--all", "--no-path"], cwd=ROOT, env=env,
                                       timeout=10, text=True, errors="replace", stderr=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError):
        moon = ""
    declared = re.search(r'"moonbitlang/async@([0-9][0-9A-Za-z.+-]*)"', (ROOT / "moon.mod").read_text())
    return {
        "moon": moon_version_fields(moon),
        "moonc": moonc_version_field(moon),
        "python": platform.python_version(),
        "moonbitlang_async_declared": declared[1] if declared else None,
    }


def inventory_results(output):
    expected = [{"id": name, "status": "passed"} for name, _ in SCENARIOS]
    try:
        result = json.loads(output)
    except ValueError:
        raise SystemExit("The independent SDK consumer did not return the scenario receipt.") from None
    if result != {"schema": SCENARIO_RESULT_SCHEMA, "scenarios": expected}:
        raise SystemExit("The independent SDK consumer did not confirm all three expected scenarios.")
    return result["scenarios"]


def json_receipt(before, expected, sdk_name, sdk_digest, cli_name, cli_digest, checks, toolchain, scenarios):
    head, clean = (None, False) if before is None else (before[0], not before[1])
    return {
        "schema": "moonipmi.offline-verification/v1",
        "source": {"kind": ("exported" if before is None else "clean_commit" if clean else "working_files"),
                   "head": head, "exact_commit": head if clean else None, "required_commit": expected},
        "platform": {"system": platform.system(), "machine": platform.machine()},
        "toolchain": toolchain,
        "sdk_archive": {"filename": sdk_name, "sha256": sdk_digest},
        "native_cli": {"filename": cli_name, "sha256": cli_digest},
        "checks": [{"id": step, "status": "passed"} for step in checks],
        "inventory_scenarios": scenarios,
        "scope": "offline_synthetic_only",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--expect-commit", metavar="FULL_SHA",
                        help="select the exact clean source commit for a build or receipt check")
    parser.add_argument("--capture-regressions", action="store_true",
                        help="also run the offline file regressions on the same native binary")
    parser.add_argument("--json-receipt", action="store_true",
                        help="write one success receipt as JSON to stdout, with progress on stderr")
    parser.add_argument("--keep-evidence", type=Path, metavar="NEW_DIR",
                        help="retain the verified ZIP, CLI and JSON receipt in a new local directory")
    parser.add_argument("--verify-evidence", type=Path, metavar="DIR",
                        help="check a retained receipt against its files without building or executing either file")
    args = parser.parse_args()
    expected = args.expect_commit
    if expected is not None and not re.fullmatch(r"(?:[0-9a-f]{40}|[0-9a-f]{64})", expected):
        parser.error("--expect-commit requires a full lowercase Git object ID")
    if args.keep_evidence is not None and expected is None:
        parser.error("--keep-evidence requires --expect-commit FULL_SHA")
    if args.verify_evidence is not None:
        if expected is None:
            parser.error("--verify-evidence requires --expect-commit FULL_SHA")
        if args.keep_evidence is not None or args.capture_regressions or args.json_receipt:
            parser.error("--verify-evidence is separate from build, retention and new receipt options")
        try:
            verify_evidence(args.verify_evidence, expected)
        except OSError as error:
            raise SystemExit(f"Retained evidence could not be read: {error}") from error
        print(f"PASS: retained SDK ZIP and native CLI match the receipt for {expected}.")
        print("No checks were rerun; this does not verify the receipt's origin.")
        return
    if not __debug__:
        raise SystemExit("Offline builds require assertions. Remove -O/-OO and unset PYTHONOPTIMIZE.")
    need_receipt = args.json_receipt or args.keep_evidence is not None
    progress = sys.stderr if args.json_receipt else sys.stdout
    checks = []

    def report(message):
        print(message, file=progress, flush=True)

    try:
        destination = evidence_destination(args.keep_evidence) if args.keep_evidence is not None else None
        before = source_state()
        if expected is not None and before != (expected, b""):
            raise SystemExit("Expected the requested clean source commit; no builds were started.")
        if before is None:
            report("Source: exported checkout (no Git commit asserted).")
        elif before[1]:
            report(f"Source: working files (HEAD {before[0]}; no exact commit asserted).")
        else:
            report(f"Source: clean commit {before[0]}")
        if not (ROOT / ".mooncakes/moonbitlang/async").is_dir() or not shutil.which("moon"):
            raise SystemExit("Install the native MoonBit toolchain and cache the checkout's dependencies first.")
        if args.capture_regressions:
            missing = [script for _, _, script in CAPTURE_CHECKS if not (ROOT / script).is_file()]
            if missing:
                raise SystemExit("Capture regressions require these source-checkout files: " + ", ".join(missing))

        env = {**os.environ, "RUST_LOG": "error", "PYTHONDONTWRITEBYTECODE": "1"}
        env.pop("PYTHONOPTIMIZE", None)
        for key in ("IPMI_PASSWORD", "IPMITOOL_PASSWORD", "IPMI_PASSWORD_FILE", "IPMITOOL_PASSWORD_FILE"):
            env.pop(key, None)

        def run(step, label, *command, capture=False):
            report(label)
            stdout = subprocess.PIPE if capture else sys.stderr if args.json_receipt else None
            result = subprocess.run(command, cwd=ROOT, env=env, timeout=210, check=True, stdout=stdout)
            checks.append(step)
            return result.stdout

        with tempfile.TemporaryDirectory(prefix="moonipmi-offline-check-") as work:
            target = Path(work) / "target"
            target.mkdir()
            run("sdk_package", "Build the local SDK archive.", "moon", "package", "--frozen", "--target-dir", str(target))
            archives = list((target / "publish").glob("pangbit-moonipmi-*.zip"))
            if len(archives) != 1:
                raise SystemExit("Expected one MoonIPMI SDK archive in the temporary target.")
            sdk = archives[0]
            sdk_digest = file_sha256(sdk)
            report("Local SDK ZIP SHA256: " + sdk_digest)
            scenario_args = ("--json-result",) if need_receipt else ()
            observed = run("independent_sdk", "Exercise three saved inventory workflows in an independent SDK consumer.",
                           sys.executable, str(EXAMPLE / "replay_saved_inventory.py"), str(sdk),
                           *scenario_args, capture=need_receipt)
            scenarios = inventory_results(observed) if need_receipt else None
            run("native_cli_build", "Build the normal native CLI.", "moon", "build", "cmd/moonipmi",
                "--target", "native", "--deny-warn", "--frozen", "--target-dir", str(target))
            binary = target / "native/debug/build/cmd/moonipmi/moonipmi.exe"
            run("inventory_cli_capture", "Exercise the CLI on local synthetic captures.",
                sys.executable, str(EXAMPLE / "replay_capture_cli.py"), str(binary))
            if args.capture_regressions:
                for step, label, script in CAPTURE_CHECKS:
                    run(step, label, sys.executable, str(ROOT / script), str(binary))
            if need_receipt:
                receipt = json_receipt(
                    before, expected, sdk.name, sdk_digest, binary.name, file_sha256(binary), checks,
                    toolchain_metadata(env), scenarios,
                )
            if source_state() != before:
                raise SystemExit("The source checkout changed during verification; do not use this receipt.")
            if destination is not None:
                keep_evidence(destination, sdk, binary, receipt)
                report("Retained and rechecked SDK ZIP, native CLI and receipt in the requested local directory.")
    except (OSError, subprocess.SubprocessError) as error:
        raise SystemExit(f"Offline verification failed: {error}") from error
    report("PASS: independent SDK consumer and native capture CLI; no device connection.")
    if args.capture_regressions:
        report("PASS: six additional local capture suites used the same native binary.")
    if args.json_receipt:
        sys.stdout.write(receipt_json_text(receipt))


if __name__ == "__main__":
    main()
