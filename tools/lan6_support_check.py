#!/usr/bin/env python3
"""Compare LAN6 support reads with fixed ipmitool on synthetic loopback."""
import argparse
import json

from lan_cli_check import execute_cli
import reference_profile


class Support:
    def __init__(self, channel, data, completion):
        self.request = bytes([channel, 50, 0, 0])
        self.reply = data, completion

    def command(self, netfn, command, request):
        if (netfn, command) == (12, 2):
            assert request == self.request
            return self.reply
        return None


def support_text(ipv6_only, dual_stack, alerts):
    return (
        "IPv6/IPv4 Support:\n"
        f"    IPv6 only: {ipv6_only}\n"
        f"    IPv4 and IPv6: {dual_stack}\n"
        f"    IPv6 Destination Addresses for LAN alerting: {alerts}\n"
    ).encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, cases = [], []

    def check(name, token, model, stdout, error=b"", *, reference_peer=True):
        clients = [("moonipmi", args.moon_client)]
        if reference_peer:
            clients.append(("ipmitool", ipmitool))
        indices = []
        for label, binary in clients:
            result, trace, elapsed = execute_cli(binary, model, ["lan6", "print", token, "support"])
            allowed = {(6, 0x3b), (6, 0x3c), (12, 2)}
            if label == "ipmitool":
                allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
            assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"]), name
            reads = [row["request_data"] for row in trace["commands"]
                     if (row["netfn"], row["command"]) == (12, 2)]
            assert reads == [model.request.hex()], (name, label, reads)
            assert trace["authenticated"] and trace["closed"], (name, label)
            assert trace["open_privilege"] == 2 and trace["rakp_role"] == 2, (name, label)
            stderr = b"Getting parameter(s)...\n"
            if error:
                stderr += b"Failed to get IPv6/IPv4 Support: " + error + b"\n"
            assert result.returncode == int(bool(error)), (name, label, result.returncode, result.stderr)
            assert result.stdout == stdout, (name, label, result.stdout)
            assert result.stderr == stderr, (name, label, result.stderr)
            indices.append(len(executions))
            executions.append({
                "client": label, "argv": result.args, "exit_code": result.returncode,
                "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                "trace": trace, "elapsed_seconds": elapsed,
            })
        cases.append({"id": "C38.support." + name, "executions": indices})
        print("PASS", name, flush=True)

    check("dual-stack", "1", Support(1, b"\x11\xfa", 0), support_text("no", "yes", "no"))
    check("ipv6-and-alerts", "0x0e", Support(14, b"\x21\xfd\x99", 0), support_text("yes", "no", "yes"))
    check("unsupported", "1", Support(1, b"", 0x80), b"", b"Parameter not supported")
    check("unavailable-channel", "14", Support(14, b"", 0xcc), b"", b"Invalid data field in request")
    check("missing-flags", "1", Support(1, b"\x11", 0), b"", b"invalid response length",
          reference_peer=False)

    with open(args.output, "w") as output:
        json.dump({
            "scope": "LAN6 support only. Synthetic suite17/User+ loopback.",
            "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
            "cases": cases, "executions": executions,
        }, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(cases)} cases")


if __name__ == "__main__":
    main()
