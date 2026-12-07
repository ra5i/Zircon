#!/usr/bin/env python3
"""Find the imports Zircon Libraries does not cover yet, across many apps.

    coverage_scan.py --tbd DIR --absent FILE --reexports FILE --out library/coverage/missing.tsv APP.ipa...

For each Mach-O in each IPA (the app, its extensions and frameworks) this runs the same plan as
core.zircon.compat_plan against the built Zircon frameworks and collects the strong imports that
neither the target iOS nor any Zircon framework provides. It also lists imports that resolve to a
Zircon trap (a symbol exported only so the app loads; calling it stops the app), read from the
frameworks' generator reports. The output TSV is the work list for the library:

    kind  where  library  symbol  apps  binaries

kind is "missing" (the binary cannot load) or "trap" (it loads, but crashes if the code path runs).
where is "app" when an app's executable or one of its frameworks needs it (the app itself cannot run
without it), else "extension" (only an extension needs it; Zircon can leave that extension out).
Rows are sorted by how many apps need them. Nothing about the apps but their names is recorded.
"""
from __future__ import annotations

import argparse
import struct
import sys
import tempfile
import zipfile
from collections import defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO))
from core.zircon.compat_plan import plan  # noqa: E402

MACHO = (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe")


def frameworks() -> list[Path]:
    return sorted(p / p.stem for p in REPO.glob("library/adapters/*/build/device/*.framework") if (p / p.stem).is_file())


def traps() -> dict[str, set[str]]:
    """Framework name -> symbols it exports only as a trap (from the adapters' generator reports)."""
    out = defaultdict(set)
    for report in REPO.glob("library/adapters/*/build/device/gen/report.txt"):
        fws = [p.stem for p in report.parents[1].glob("*.framework")]
        for line in report.read_text(errors="replace").splitlines():
            parts = line.split()
            if len(parts) >= 2 and parts[0] in ("trap", "trap-async", "zero-data"):
                for fw in fws:
                    out[fw].add(parts[1] if parts[1].startswith("_") else "_" + parts[1])
    return out


def machos(ipa: Path, work: Path):
    with zipfile.ZipFile(ipa) as z:
        for info in z.infolist():
            if info.is_dir() or info.file_size < 4096 or "/_CodeSignature/" in info.filename:
                continue
            with z.open(info) as f:
                if f.read(4) not in MACHO:
                    continue
            dest = work / info.filename
            dest.parent.mkdir(parents=True, exist_ok=True)
            with z.open(info) as src, open(dest, "wb") as dst:
                while chunk := src.read(1 << 22):
                    dst.write(chunk)
            yield info.filename.split(".app/", 1)[-1], dest


def thin(path: Path) -> Path:
    """The arm64 slice of a fat file, else the file."""
    data = path.read_bytes()
    if data[:4] != b"\xca\xfe\xba\xbe":
        return path
    n = struct.unpack_from(">I", data, 4)[0]
    for i in range(n):
        cputype, _sub, off, size, _align = struct.unpack_from(">IIIII", data, 8 + 20 * i)
        if cputype == 0x0100000C:
            out = path.with_suffix(".arm64")
            out.write_bytes(data[off:off + size])
            return out
    return path


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("ipas", nargs="+")
    ap.add_argument("--tbd", required=True)
    ap.add_argument("--absent", required=True)
    ap.add_argument("--reexports", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    absent = set(Path(a.absent).read_text().split())
    fws = frameworks()
    trapped = traps()
    apps, bins, places = defaultdict(set), defaultdict(set), defaultdict(set)   # (kind, lib, sym) -> ...
    for ipa in map(Path, a.ipas):
        app = ipa.stem
        with tempfile.TemporaryDirectory() as tmp:
            for rel, path in machos(ipa, Path(tmp)):
                try:
                    groups, unresolved, _linked, _weak = plan(thin(path), Path(a.tbd), absent, Path(a.reexports), [], fws)
                except Exception as e:                       # noqa: BLE001 - report and keep scanning
                    print(f"{app}: {rel}: {e}", file=sys.stderr)
                    continue
                where = "extension" if ".appex/" in rel else "app"
                for lib, sym in unresolved:
                    apps[("missing", lib, sym)].add(app); bins[("missing", lib, sym)].add(f"{app}:{rel}")
                    places[("missing", lib, sym)].add(where)
                for (lib, target), syms in groups.items():
                    stubs = set().union(*(v for fw, v in trapped.items() if f"/{fw}.framework/" in target or target.endswith(fw)))
                    for sym in syms:
                        if sym in stubs:
                            apps[("trap", lib, sym)].add(app); bins[("trap", lib, sym)].add(f"{app}:{rel}")
                            places[("trap", lib, sym)].add(where)
        print(f"{app}: scanned", file=sys.stderr)
    where = {k: "app" if "app" in places[k] else "extension" for k in apps}
    rows = sorted(apps, key=lambda k: (where[k] != "app", k[0] != "missing", -len(apps[k]), k[1], k[2]))
    out = Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w") as f:
        f.write("# kind\twhere\tlibrary\tsymbol\tapps\tbinaries (generated by tools/coverage_scan.py)\n")
        for k in rows:
            f.write(f"{k[0]}\t{where[k]}\t{k[1]}\t{k[2]}\t{','.join(sorted(apps[k]))}\t{len(bins[k])}\n")
    missing = sum(1 for k in rows if k[0] == "missing")
    print(f"{missing} missing, {len(rows) - missing} trapped symbols -> {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
