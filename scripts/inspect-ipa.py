#!/usr/bin/env python3
"""ZIRCON Milestone 1 CLI: import an .ipa/.app and write inventory reports.

Usage: .venv/bin/python scripts/inspect-ipa.py <input> [--provenance TEXT]
Output: <work-base>/<sha256>/reports/{app-inventory.json,APP_INVENTORY.md}
(default work-base: ./zircon-work)
"""
import argparse
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO / "core"))

from zircon.inventory import build_inventory, validate, write_reports  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("input")
    ap.add_argument("--provenance")
    ap.add_argument("--work-base", default="zircon-work")
    a = ap.parse_args()
    inv = build_inventory(Path(a.input), Path(a.work_base), a.provenance)
    validate(inv)
    j, m = write_reports(inv, Path(inv["source"]["work_dir"]) / "reports")
    print(f"sha256={inv['source_sha256']} files={len(inv['files'])} bundles={len(inv['bundles'])} "
          f"warnings={len(inv['warnings'])}\n{j}\n{m}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
