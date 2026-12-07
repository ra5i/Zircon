#!/usr/bin/env python3
"""Build the iOS symbol database Zircon Libraries ships (library/db/ios-<version>.zdb).

    build_os_db.py --tbd DIR --absent FILE --reexports FILE --os 16.1.2 --out library/db/ios-16.1.2.zdb

The patcher's universal mode reads it to decide, for every import of an app, whether the target iOS
provides the symbol, which library exports it, or that nothing does. Format (gzip, UTF-8 lines):

    zircon-os-db 1 <os version>
    L <install name>            one per library, in index order
    P <install name>            libraries that exist on this iOS but have no symbol data here
    A <install name>            libraries that do not exist on this iOS (any system library listed
                                neither as L nor as P does not exist either)
    R <library> <reexported>    library re-exports (LC_REEXPORT_DYLIB)
    S <symbol> <i>[,<i>...]     libraries (by index) exporting the symbol directly; sorted by symbol
"""
import argparse
import gzip
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core.zircon.missing_symbols import parse_tbds  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--tbd", required=True); ap.add_argument("--absent", required=True)
    ap.add_argument("--reexports", required=True); ap.add_argument("--os", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--present", action="append", default=[], help="file listing install names that exist")
    ap.add_argument("--runtime", help="an iOS (simulator) RuntimeRoot of the same version, for its library list")
    a = ap.parse_args()
    exports, rx = parse_tbds(Path(a.tbd))
    for line in Path(a.reexports).read_text().splitlines():
        if "\t" in line:
            x, y = line.split("\t"); rx[x].add(y)
    absent = sorted(set(Path(a.absent).read_text().split()))
    libs = sorted(set(exports) | set(rx) | {y for v in rx.values() for y in v})
    index = {lib: i for i, lib in enumerate(libs)}
    owners = {}
    for lib, names in exports.items():
        for n in names:
            owners.setdefault(n, []).append(index[lib])
    present = set()
    for f in a.present:
        present |= {l.strip() for l in Path(f).read_text().splitlines() if l.startswith("/")}
    if a.runtime:
        root = Path(a.runtime)
        for fw in [*root.glob("System/Library/Frameworks/*.framework"), *root.glob("System/Library/PrivateFrameworks/*.framework"),
                   *root.glob("System/Library/SubFrameworks/*.framework")]:
            present.add("/" + str(fw.relative_to(root)) + "/" + fw.stem)
        for d in root.glob("usr/lib/**/*.dylib"):
            present.add("/" + str(d.relative_to(root)))
    present = sorted(present - set(libs) - set(absent))
    with gzip.open(a.out, "wt", encoding="utf-8", compresslevel=9) as f:
        f.write(f"zircon-os-db 1 {a.os}\n")
        f.writelines(f"L {lib}\n" for lib in libs)
        f.writelines(f"P {lib}\n" for lib in present)
        f.writelines(f"A {lib}\n" for lib in absent)
        f.writelines(f"R {x} {y}\n" for x in sorted(rx) for y in sorted(rx[x]))
        f.writelines(f"S {n} {','.join(map(str, sorted(owners[n])))}\n" for n in sorted(owners))
    print(f"{len(libs)} libraries with symbols, {len(present)} more present, {len(owners)} symbols, {len(absent)} absent -> {a.out} "
          f"({Path(a.out).stat().st_size >> 10} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
