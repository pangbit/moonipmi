"""Review separate synthetic SDR, SEL and FRU snapshots using the normal CLI."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

EXAMPLE = Path(__file__).resolve().parent
SEL_DESCRIPTIONS = {
    "original": ["Present"],
    "empty-slot": ["Present", "Absent"],
    "replacement": ["Present", "Absent", "Present"],
    "original-fru-unreadable": ["Present"],
}


def required_rows(output, text_prefix):
    return [line.split(":", 1)[1].strip() for line in output.splitlines() if line.startswith(text_prefix)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("moonipmi", type=Path, help="path to the native MoonIPMI executable just built")
    cli = parser.parse_args().moonipmi.resolve(strict=True)
    inventory = json.loads((EXAMPLE / "snapshots.json").read_text())
    sel_snapshots = json.loads((EXAMPLE / "saved_inventory_sel.json").read_text())
    sdr_records = [bytes.fromhex(raw) for raw in inventory["sdr_records"]]
    sdr_rows = [f"0x{int.from_bytes(r[:2], 'little'):04x},0x{r[3]:02x},{r[5:].hex()}" for r in sdr_records]
    assert set(inventory["snapshots"]) == set(sel_snapshots) == set(SEL_DESCRIPTIONS)

    def run(*args):
        result = subprocess.run([str(cli), *map(str, args)], capture_output=True, text=True,
                                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}, timeout=10)
        if result.returncode or result.stderr:
            raise SystemExit(f"{' '.join(map(str, args))}: {result.stderr.strip() or result.returncode}")
        return result.stdout

    def require(condition, detail):
        if not condition:
            raise SystemExit(detail)

    verdicts = []
    with tempfile.TemporaryDirectory(prefix="moonipmi-saved-cli-") as temp:
        for name, snapshot in inventory["snapshots"].items():
            directory = Path(temp) / name
            directory.mkdir()
            sdr = directory / "sdr.bin"
            sdr.write_bytes(b"".join(sdr_records))
            require(run("-c", "sdr", "readraw", sdr).splitlines() == sdr_rows, name + ": SDR bytes changed")
            locator_text = run("sdr", "readraw", sdr)
            require(required_rows(locator_text, "Local FRU ID") == ["0x0a", "0x0a"],
                    name + ": expected two locator records for local FRU 0x0a")

            sel = directory / "sel.bin"
            sel_entries = [bytes.fromhex(value) for value in sel_snapshots[name]]
            sel.write_bytes(b"".join(sel_entries))
            sel_rows = [f"0x{int.from_bytes(e[:2], 'little'):04x},0x{e[2]:02x},{e.hex()}" for e in sel_entries]
            require(run("-c", "sel", "readraw", sel).splitlines() == sel_rows, name + ": raw SEL rows changed")
            sel_text = run("sel", "readraw", sel)
            descriptions = required_rows(sel_text, "Description")
            require(descriptions == SEL_DESCRIPTIONS[name], name + ": recorded transitions changed")
            require(not any(text in sel_text for text in ("PSU 1 presence", "Product Serial", "Product Asset Tag")),
                    name + ": SEL result inferred a link to other capture files")

            if snapshot["fru_image"]:
                fru = directory / "fru.bin"
                fru.write_bytes(bytes.fromhex(snapshot["fru_image"]))
                decoded = run("fru", "decode", fru)
                expected = snapshot["expected"]["fru print"]["stdout"]
                labels = (" Product Serial ", " Product Asset Tag ")
                values = []
                for label in labels:
                    want = sorted(set(required_rows("\n".join(expected), label)))
                    got = required_rows(decoded, label)
                    require(len(want) == 1 and got == want, name + ": FRU " + label.strip() + " differs")
                    values.extend(got)
                identity = " / ".join(values)
            else:
                identity = "unknown (no saved FRU image)"
            verdicts.append(f"{name}: recorded SEL {', '.join(descriptions)}; separately saved FRU {identity}")

    for text in verdicts:
        print(text)
    print("PASS: four synthetic snapshots, three local capture readers, no identity inferred from SEL.")


if __name__ == "__main__":
    main()
