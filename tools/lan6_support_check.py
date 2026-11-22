#!/usr/bin/env python3
"""Compare LAN6 read selectors with fixed ipmitool on synthetic loopback."""
import argparse
import json
from ipaddress import IPv6Address

from lan_cli_check import execute_cli
import reference_profile


class Lan6Parameter:
    def __init__(self, channel, selector, data, completion, *, index=None):
        self.request = bytes([channel, selector, 0 if index is None else index, 0])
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


def status_text(static_max, dynamic_max, dhcpv6, slaac):
    return (
        "IPv6 Status:\n"
        f"    Static address max:  {static_max}\n"
        f"    Dynamic address max: {dynamic_max}\n"
        f"    DHCPv6 support:      {dhcpv6}\n"
        f"    SLAAC support:       {slaac}\n"
    ).encode()


def address_record_text(field_name, index, first_line, address, prefix, status):
    return (
        f"{field_name} {index}:\n"
        f"{first_line}\n"
        f"    Address:        {address}/{prefix}\n"
        f"    Status:         {status}\n"
    ).encode()


def main():
    parameters = {
        "support": (50, "IPv6/IPv4 Support"),
        "enables": (51, "IPv6/IPv4 Addressing Enables"),
        "traffic_class": (52, "IPv6 Header Traffic Class"),
        "static_hops": (53, "IPv6 Header Static Hop Limit"),
        "flow_label": (54, "IPv6 Header Flow Label"),
        "status": (55, "IPv6 Status"),
        "static_addr": (56, "IPv6 Static Address"),
        "dynamic_addr": (59, "IPv6 Dynamic Address"),
    }
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--selector", choices=parameters, default="support")
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, cases = [], []
    selector, field_name = parameters[args.selector]

    def check(name, channel, data, completion, stdout, error=b"", *,
              token=None, index=None, reference_peer=True):
        model = Lan6Parameter(channel, selector, data, completion, index=index)
        command = ["lan6", "print", token if token is not None else str(channel), args.selector]
        if index is not None:
            command.append(str(index))
        stderr = b"Getting parameter(s)...\n"
        if error:
            stderr += f"Failed to get {field_name}: ".encode() + error + b"\n"
        clients = [("moonipmi", args.moon_client)]
        if reference_peer:
            clients.append(("ipmitool", ipmitool))
        indices = []
        for label, binary in clients:
            result, trace, elapsed = execute_cli(binary, model, command)
            allowed = {(6, 0x3b), (6, 0x3c), (12, 2)}
            if label == "ipmitool":
                allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
            assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"]), name
            reads = [row["request_data"] for row in trace["commands"]
                     if (row["netfn"], row["command"]) == (12, 2)]
            assert reads == [model.request.hex()], (name, label, reads)
            assert trace["authenticated"] and trace["closed"], (name, label)
            assert trace["open_privilege"] == 2 and trace["rakp_role"] == 2, (name, label)
            assert result.returncode == int(bool(error)), (name, label, result.returncode, result.stderr)
            assert result.stdout == stdout, (name, label, result.stdout)
            assert result.stderr == stderr, (name, label, result.stderr)
            indices.append(len(executions))
            executions.append({
                "client": label, "argv": result.args, "exit_code": result.returncode,
                "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                "trace": trace, "elapsed_seconds": elapsed,
            })
        cases.append({"id": f"C38.{args.selector}.{name}", "executions": indices})
        print("PASS", name, flush=True)

    if args.selector == "enables":
        for value, mode in [(0, "ipv4"), (1, "ipv6"), (2, "both")]:
            stdout = f"{field_name}: {mode}\n".encode()
            check(mode, 14, bytes([0x11, value]), 0, stdout)
    elif args.selector in ("traffic_class", "static_hops"):
        value = 184 if args.selector == "traffic_class" else 255
        check("header-byte", 14, bytes([0x11, value]), 0, f"{field_name}: {value}\n".encode())
    elif args.selector == "flow_label":
        check("flow-label", 14, b"\x11\x0a\xbc\xde", 0, b"IPv6 Header Flow Label: 703710\n")
    elif args.selector == "status":
        check("dhcpv6", 14, b"\x11\x02\x07\xfd", 0, status_text(2, 7, "yes", "no"))
        check("slaac", 1, b"\x11\x00\xff\x02", 0, status_text(0, 255, "no", "yes"))
    elif args.selector == "static_addr":
        address = "2001:db8:0:1::20"
        active_record = b"\x11\x02\x80" + IPv6Address(address).packed + b"\x40\x00"
        stdout = address_record_text(field_name, 2, "    Enabled:        yes", address, 64, "active")
        check("active", 14, active_record, 0, stdout, index=2)
        empty_record = b"\x11\x00\x00" + bytes(16) + b"\x00\x01"
        stdout = address_record_text(field_name, 0, "    Enabled:        no", "::", 0, "disabled")
        check("unconfigured", 1, empty_record, 0, stdout, index=0)
    elif args.selector == "dynamic_addr":
        address = "2001:db8:0:1::32"
        active_record = b"\x11\x02\x01" + IPv6Address(address).packed + b"\x40\x00"
        stdout = address_record_text(field_name, 2, "    Source/Type:    SLAAC", address, 64, "active")
        check("slaac-active", 14, active_record, 0, stdout, index=2)
        address = "2001:db8:0:2::44"
        deprecated_record = b"\x11\x03\x02" + IPv6Address(address).packed + b"\x80\x04"
        stdout = address_record_text(field_name, 3, "    Source/Type:    DHCPv6", address, 128, "deprecated")
        check("dhcpv6-deprecated", 1, deprecated_record, 0, stdout, index=3)
    else:
        check("dual-stack", 1, b"\x11\xfa", 0, support_text("no", "yes", "no"))
        check("ipv6-and-alerts", 14, b"\x21\xfd\x99", 0, support_text("yes", "no", "yes"), token="0x0e")
    check("unsupported", 1, b"", 0x80, b"", b"Parameter not supported",
          index=2 if args.selector in ("static_addr", "dynamic_addr") else None)
    if args.selector == "support":
        check("unavailable-channel", 14, b"", 0xcc, b"", b"Invalid data field in request")
        check("missing-flags", 1, b"\x11", 0, b"", b"invalid response length", reference_peer=False)
    elif args.selector == "status":
        check("missing-status-flags", 14, b"\x11\x02\x07", 0, b"", b"invalid response length",
              reference_peer=False)
    elif args.selector in ("static_addr", "dynamic_addr"):
        check("short-record", 14, active_record[:-1], 0, b"", b"invalid response length",
              index=2, reference_peer=False)

    with open(args.output, "w") as output:
        json.dump({
            "scope": f"LAN6 {args.selector} only. Synthetic suite17/User+ loopback.",
            "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
            "cases": cases, "executions": executions,
        }, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(cases)} cases")


if __name__ == "__main__":
    main()
