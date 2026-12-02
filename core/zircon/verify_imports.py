"""Check that every strong import of a (patched) Mach-O resolves on a target OS.

System libraries are checked against the target OS's TBD exports (with
re-export edges); libraries bundled with the app (@rpath/...) are checked
against the exports of the given bundled Mach-O files.

Usage:
  python -m core.zircon.verify_imports <binary> <tbd_dir> <absent_libs.txt> <reexports.tsv> [bundled.dylib ...]
Prints a summary and every unresolved strong import; exit status 1 if any.
"""
from __future__ import annotations

import sys
from collections import defaultdict
from pathlib import Path

import lief

from core.zircon.imports import image_imports
from core.zircon.missing_symbols import parse_tbds, resolver

lief.logging.disable()


def exports_of(path: Path) -> tuple[str, set[str]]:
    b = lief.MachO.parse(str(path)).at(0)
    install = next((lib.name for lib in b.libraries
                    if lib.command == lief.MachO.LoadCommand.TYPE.ID_DYLIB), str(path))
    names = {s.name for s in b.exported_symbols}
    # LIEF's export list omits absolute symbols; take them from the export trie.
    if b.has_dyld_exports_trie:
        names |= {e.symbol.name for e in b.dyld_exports_trie.exports if e.symbol}
    return install, names


def verify(binary: Path, tbd_dir: Path, absent: set[str], reexport_tsv: Path, bundled: list[Path]) -> dict:
    exports, reexports = parse_tbds(tbd_dir)
    for line in reexport_tsv.read_text().splitlines():
        a, b = line.split("\t")
        reexports[a].add(b)
    visible = resolver(exports, reexports)
    ours = dict(exports_of(p) for p in bundled)
    dylibs, imports = image_imports(binary)
    by_short = {}
    for d in dylibs:
        base = d.rsplit("/", 1)[-1]
        by_short[base.removesuffix(".dylib")] = d
        by_short[base] = d
        by_short.setdefault(base.split(".")[0], d)
    res = {"checked": 0, "unresolved_strong": defaultdict(list), "unresolved_weak": 0, "unchecked_libs": set()}
    for lib, sym, kind in imports:
        path = by_short.get(lib, lib)
        if path.startswith(("/System/", "/usr/lib/")):
            ok = path not in absent and sym in visible(path)
        elif path in ours:
            ok = sym in ours[path]
        else:
            res["unchecked_libs"].add(path)
            continue
        res["checked"] += 1
        if not ok:
            if kind == "strong":
                res["unresolved_strong"][path].append(sym)
            else:
                res["unresolved_weak"] += 1
    return res


def main(argv: list[str]) -> int:
    binary, tbd, absent_file, rx = map(Path, argv[1:5])
    absent = set(absent_file.read_text().split()) if absent_file.exists() else set()
    r = verify(binary, tbd, absent, rx, [Path(p) for p in argv[5:]])
    n = sum(len(v) for v in r["unresolved_strong"].values())
    print(f"checked {r['checked']} imports; unresolved strong {n}; unresolved weak (bind to NULL) {r['unresolved_weak']}")
    print(f"not checked (app-bundled, not given): {sorted(r['unchecked_libs'])}")
    for lib, syms in sorted(r["unresolved_strong"].items()):
        for s in syms:
            print(f"UNRESOLVED\t{lib}\t{s}")
    return 1 if n else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
