#!/usr/bin/env python3
"""Compare chassis POH and identify CLI behavior with fixed ipmitool."""
import argparse
import json
import time

from lan_cli_check import execute_cli
import reference_profile


class AuxModel:
    def __init__(self, *, poh=None, poh_completion=0, identify_completion=0,
                 delay=0, close_completion=0, close_delay=0):
        self.poh = bytes([1, 1, 0, 0, 1]) if poh is None else poh
        self.poh_completion, self.identify_completion = poh_completion, identify_completion
        self.delay, self.close_completion, self.close_delay = delay, close_completion, close_delay
        self.identify_requests = []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 0x0f):
            assert not request
            if self.delay:
                time.sleep(self.delay)
            return self.poh, self.poh_completion
        if (netfn, command) == (0, 4):
            self.identify_requests.append(bytes(request))
            if self.delay:
                time.sleep(self.delay)
            return b"", self.identify_completion
        if (netfn, command) == (6, 0x3c):
            if self.close_delay:
                time.sleep(self.close_delay)
            return b"", self.close_completion
        return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, command):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command)
        allowed = {(0, 0x0f), (0, 4), (6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
        if "open_privilege" in trace:
            assert trace["open_privilege"] == 2 and trace["rakp_role"] == 2
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                           "exit_code": result.returncode, "trace": trace,
                           "identify_requests": [request.hex() for request in model.identify_requests],
                           "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        leaves.append({"id": "C05.chassis-aux." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    def compare(name, command, *, expected_code=0, close=True, identify=None, **model_args):
        models = [AuxModel(**model_args), AuxModel(**model_args)]
        moon, mid = run(models[0], True, command)
        ref, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == expected_code, (name, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        if name == "identify.rejected--1" and not executions[rid]["trace"].get("open_privilege"):
            assert not models[0].identify_requests and not models[1].identify_requests
            record(name, "DIFFERENCE_REFERENCE_GETOPT", [mid, rid],
                   reason="reference rejects the negative token before opening a session on this platform")
            return
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr, (name, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        if identify is not None:
            assert models[0].identify_requests == models[1].identify_requests == identify, (name, models[0].identify_requests, models[1].identify_requests, identify)
        else:
            assert models[0].identify_requests == models[1].identify_requests, name
        if close:
            assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"], name
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, raw in [
        ("zero", bytes(5)),
        ("one-minute", bytes([1, 1, 0, 0, 0])),
        ("one-hour", bytes([1, 60, 0, 0, 0])),
        ("one-day", bytes([1, 64, 5, 0, 0])),
        ("unit-59", bytes([59, 1, 0, 0, 0])),
        ("unit-60", bytes([60, 1, 0, 0, 0])),
        ("rounding-boundary", bytes([1, 1, 0, 0, 1])),
        ("maximum", bytes([255]) * 5),
    ]:
        compare("poh." + name, ["chassis", "poh"], poh=raw)
    compare("poh.extra-byte", ["chassis", "poh", "ignored"], poh=bytes([1, 1, 0, 0, 1, 0xaa]))
    for completion in (0xc1, 0xd4):
        compare(f"poh.completion-{completion:02x}", ["chassis", "poh"], expected_code=1,
                poh=b"", poh_completion=completion)
    compare("poh.late-response", ["chassis", "poh"], expected_code=1, delay=1.2, close=False)
    compare("poh.close-completion-error", ["chassis", "poh"], close_completion=0xd4)
    compare("poh.close-timeout", ["chassis", "poh"], close_delay=1.2, close=False)

    for size in (0, 4):
        model = AuxModel(poh=bytes(size))
        result, mid = run(model, True, ["chassis", "poh"])
        assert result.returncode == 1 and result.stderr == b"Unexpected data length received.\n"
        record(f"poh.short-{size}", "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    compare("identify.default", ["chassis", "identify"], identify=[b""])
    compare("identify.force", ["chassis", "identify", "force"], identify=[b"\x00\x01"])
    for text, value in [("0", 0), ("1", 1), ("8", 8), ("010", 8), ("0xff", 255), (" \t+0x01", 1)]:
        compare(f"identify.interval-{text.strip()}", ["chassis", "identify", text], identify=[bytes([value])])
    compare("identify.extra-arguments", ["chassis", "identify", "1", "force"], identify=[b"\x01"])
    compare("identify.help", ["chassis", "identify", "help"], expected_code=1, identify=[])
    for text in ("invalid", "-1", "256"):
        compare("identify.rejected-" + text, ["chassis", "identify", text], expected_code=1, identify=[])
    compare("identify.force-completion-c1", ["chassis", "identify", "force"], expected_code=1,
            identify=[b"\x00\x01"], identify_completion=0xc1)
    compare("identify.interval-completion-d4", ["chassis", "identify", "10"], expected_code=1,
            identify=[b"\x0a"], identify_completion=0xd4)
    compare("identify.late-response", ["chassis", "identify", "2"], expected_code=1,
            identify=[b"\x02"], delay=1.2, close=False)
    compare("identify.close-completion-error", ["chassis", "identify", "1"], identify=[b"\x01"], close_completion=0xd4)
    compare("identify.close-timeout", ["chassis", "identify", "2"], identify=[b"\x02"], close_delay=1.2, close=False)

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual chassis POH/identify CLI against fixed ipmitool on synthetic loopback; unsafe short reads stay local boundaries",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
