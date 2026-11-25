"""Build the saved-inventory SDK demo and exercise the real offline CLI."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

EXAMPLE = Path(__file__).resolve().parent
ROOT = EXAMPLE.parents[1]
CAPTURE_CHECKS = (
    ("Verify saved FRU inventories and declarations.", "tools/fru_file_check.py"),
    ("Verify saved power supply input ratings.", "tools/fru_power_input_check.py"),
    ("Verify saved DC rail voltage fields.", "tools/fru_rail_voltage_check.py"),
    ("Verify saved SDR records.", "tools/sdr_file_check.py"),
    ("Verify saved SEL records.", "tools/sel_readraw_check.py"),
    ("Verify saved host replies.", "tools/host_capabilities_file_check.py"),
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--expect-commit", metavar="FULL_SHA",
                        help="require the exact clean source commit before and after running")
    parser.add_argument("--capture-regressions", action="store_true",
                        help="also run the offline file regressions on the same native binary")
    args = parser.parse_args()
    expected = args.expect_commit
    if expected and not re.fullmatch(r"(?:[0-9a-f]{40}|[0-9a-f]{64})", expected):
        parser.error("--expect-commit requires a full lowercase Git object ID")
    try:
        before = source_state()
        if expected is not None and before != (expected, b""):
            raise SystemExit("Expected the requested clean source commit; no builds were started.")
        if before is None:
            print("Source: exported checkout (no Git commit asserted).", flush=True)
        elif before[1]:
            print(f"Source: working files (HEAD {before[0]}; no exact commit asserted).", flush=True)
        else:
            print(f"Source: clean commit {before[0]}", flush=True)
        if not (ROOT / ".mooncakes/moonbitlang/async").is_dir() or not shutil.which("moon"):
            raise SystemExit("Install the native MoonBit toolchain and cache the checkout's dependencies first.")
        if args.capture_regressions:
            missing = [script for _, script in CAPTURE_CHECKS if not (ROOT / script).is_file()]
            if missing:
                raise SystemExit("Capture regressions require these source-checkout files: " + ", ".join(missing))

        env = {**os.environ, "RUST_LOG": "error", "PYTHONDONTWRITEBYTECODE": "1"}
        for key in ("IPMI_PASSWORD", "IPMITOOL_PASSWORD", "IPMI_PASSWORD_FILE", "IPMITOOL_PASSWORD_FILE"):
            env.pop(key, None)

        def run(label, *command):
            print(label, flush=True)
            subprocess.run(command, cwd=ROOT, env=env, timeout=210, check=True)

        with tempfile.TemporaryDirectory(prefix="moonipmi-offline-check-") as work:
            target = Path(work) / "target"
            target.mkdir()
            run("Build the local SDK archive.", "moon", "package", "--frozen", "--target-dir", str(target))
            archives = list((target / "publish").glob("pangbit-moonipmi-*.zip"))
            if len(archives) != 1:
                raise SystemExit("Expected one MoonIPMI SDK archive in the temporary target.")
            sdk = archives[0]
            print("Local SDK ZIP SHA256: " + hashlib.sha256(sdk.read_bytes()).hexdigest(), flush=True)
            run("Exercise three saved inventory workflows in an independent SDK consumer.",
                sys.executable, str(EXAMPLE / "replay_saved_inventory.py"), str(sdk))
            run("Build the normal native CLI.", "moon", "build", "cmd/moonipmi",
                "--target", "native", "--deny-warn", "--frozen", "--target-dir", str(target))
            binary = target / "native/debug/build/cmd/moonipmi/moonipmi.exe"
            run("Exercise the CLI on local synthetic captures.",
                sys.executable, str(EXAMPLE / "replay_capture_cli.py"), str(binary))
            if args.capture_regressions:
                for label, script in CAPTURE_CHECKS:
                    run(label, sys.executable, str(ROOT / script), str(binary))

        if source_state() != before:
            raise SystemExit("The source checkout changed during verification; do not use this receipt.")
    except (OSError, subprocess.SubprocessError) as error:
        raise SystemExit(f"Offline verification failed: {error}") from error
    print("PASS: independent SDK consumer and native capture CLI; no device connection.")
    if args.capture_regressions:
        print("PASS: six additional local capture suites used the same native binary.")


if __name__ == "__main__":
    main()
