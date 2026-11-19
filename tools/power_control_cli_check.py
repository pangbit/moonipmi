#!/usr/bin/env python3
"""Compare chassis power-control commands and side effects with fixed ipmitool."""
import argparse
import json
import time

from lan_cli_check import execute_cli
import reference_profile


class PowerModel:
    def __init__(self, *, completion=0, extra=b"", delay=0, close_completion=0, close_delay=0):
        self.completion, self.extra, self.delay = completion, extra, delay
        self.close_completion, self.close_delay = close_completion, close_delay
        self.power_on = False
        self.actions, self.requests = [], []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 2):
            assert len(request) == 1 and request[0] <= 5
            action = request[0]
            self.requests.append((netfn, command, request.hex()))
            self.actions.append(action)
            if self.completion == 0:
                if action == 1:
                    self.power_on = True
                elif action in (0, 5):
                    self.power_on = False
                elif action in (2, 3):
                    self.power_on = True
            if self.delay:
                time.sleep(self.delay)
            return self.extra, self.completion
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
        allowed = {(0, 2), (6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == 2
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                           "exit_code": result.returncode, "trace": trace, "actions": model.actions,
                           "power_on": model.power_on, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        leaves.append({"id": "C06.power-control." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    def compare(name, command, *, expected_code=0, actions=None, power_on=False, close=True, **model_args):
        models = [PowerModel(**model_args), PowerModel(**model_args)]
        moon, mid = run(models[0], True, command)
        ref, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == expected_code, (name, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr, (name, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        expected_actions = actions if actions is not None else []
        assert models[0].actions == models[1].actions == expected_actions, name
        assert models[0].power_on == models[1].power_on == power_on, name
        assert models[0].requests == models[1].requests, name
        if close:
            assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"], name
        record(name, "PASS_STDOUT_STDERR_EXIT_STATE_AND_READS", [mid, rid])

    cases = [
        ("on", "Up/On", 1, True), ("up", "Up/On", 1, True),
        ("off", "Down/Off", 0, False), ("down", "Down/Off", 0, False),
        ("cycle", "Cycle", 2, True), ("reset", "Reset", 3, True),
        ("diag", "Diag", 4, False), ("soft", "Soft", 5, False), ("acpi", "Soft", 5, False),
    ]
    for action, label, selector, expected_on in cases:
        for family in ("chassis", "power"):
            compare(f"{family}.{action}", [family, "power", action] if family == "chassis" else [family, action],
                    actions=[selector], power_on=expected_on)

    for command in (["chassis", "power"], ["chassis", "power", "help"], ["power"], ["power", "help"]):
        compare("help." + ".".join(command), command)

    for family in ("chassis", "power"):
        command = [family, "power", "invalid"] if family == "chassis" else [family, "invalid"]
        compare(f"{family}.invalid", command, expected_code=1)

    compare("chassis.extra-arguments", ["chassis", "power", "on", "off"], actions=[1], power_on=True)
    compare("power.extra-arguments", ["power", "off", "on"], actions=[0], power_on=False)
    compare("extra-success-data", ["chassis", "power", "on"], actions=[1], power_on=True, extra=b"\xaa")

    for completion in (0xc1, 0xd4):
        compare(f"completion-{completion:02x}", ["chassis", "power", "reset"], expected_code=1,
                actions=[3], completion=completion)
    compare("late-response", ["power", "cycle"], expected_code=1, actions=[2], power_on=True, delay=1.2, close=False)
    compare("close-completion-error", ["chassis", "power", "on"], actions=[1], power_on=True,
            close_completion=0xd4)
    compare("close-timeout", ["power", "reset"], actions=[3], power_on=True, close_delay=1.2, close=False)

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual chassis power-control CLI and synthetic side effects; late responses are uncertain and never retried; no hardware contacted",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
