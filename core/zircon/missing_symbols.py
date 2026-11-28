"""Compute which imports of an app binary an OS version cannot satisfy.

Inputs: TBD v4 stubs exported from that OS's dyld_shared_cache (`ipsw dyld tbd`)
and an imports table of `lib<TAB>symbol<TAB>strong|weak` (from `nm -m -u`).
Re-exported libraries are followed recursively, as dyld does. Re-export
edges should come from the images' LC_REEXPORT_DYLIB commands (optional TSV),
because TBD stubs can omit nested re-exports.
"""
from __future__ import annotations

import re
import sys
from collections import defaultdict
from pathlib import Path

KEYS = {"symbols": "", "weak-symbols": "", "thread-local-symbols": "",
        "objc-classes": "class", "objc-eh-types": "eh", "objc-ivars": "ivar"}


def _items(block: str) -> list[str]:
    return [t.strip().strip("'\"") for t in block.split(",") if t.strip().strip("'\"")]


def parse_tbds(tbd_dir: Path) -> tuple[dict[str, set], dict[str, set]]:
    exports: dict[str, set] = defaultdict(set)
    reexports: dict[str, set] = defaultdict(set)
    for f in Path(tbd_dir).glob("*.tbd"):
        for doc in f.read_text(errors="replace").split("--- !tapi-tbd")[1:]:
            m = re.search(r"install-name:\s*'?([^'\n]+)'?", doc)
            if not m:
                continue
            name = m.group(1).strip()
            for key, block in re.findall(r"^\s*([a-z-]+):\s*\[(.*?)\]", doc, flags=re.S | re.M):
                if key == "libraries":
                    reexports[name].update(_items(block))
                elif key in KEYS:
                    kind = KEYS[key]
                    for s in _items(block):
                        if kind == "class":
                            exports[name].update({f"_OBJC_CLASS_$_{s}", f"_OBJC_METACLASS_$_{s}"})
                        elif kind == "eh":
                            exports[name].add(f"_OBJC_EHTYPE_$_{s}")
                        elif kind == "ivar":
                            exports[name].add(f"_OBJC_IVAR_$_{s}")
                        else:
                            exports[name].add(s)
    return exports, reexports


def resolver(exports, reexports):
    cache: dict[str, set] = {}

    def visible(lib: str, seen=None) -> set:
        if lib in cache:
            return cache[lib]
        seen = seen or set()
        if lib in seen:
            return set()
        seen.add(lib)
        out = set(exports.get(lib, ()))
        for r in reexports.get(lib, ()):
            out |= visible(r, seen)
        cache[lib] = out
        return out
    return visible


def short_lib(name: str) -> str:
    """nm prints a short name ('ActivityKit', 'libswiftCore'); map to install names."""
    return name


def compute(imports_file: Path, dylibs_file: Path, tbd_dir: Path, absent: set[str],
            reexport_tsv: Path | None = None) -> dict:
    exports, reexports = parse_tbds(tbd_dir)
    if reexport_tsv and Path(reexport_tsv).exists():
        # LC_REEXPORT_DYLIB edges read from the cache images are authoritative;
        # TBD stubs can omit nested re-exports (seen: UIKitCore -> UIFoundation).
        for line in Path(reexport_tsv).read_text().splitlines():
            a, b = line.split("\t")
            reexports[a].add(b)
    visible = resolver(exports, reexports)
    by_short = {}
    for d in Path(dylibs_file).read_text().split():
        base = d.rsplit("/", 1)[-1]
        by_short[base.removesuffix(".dylib")] = d
        by_short[base] = d
        by_short.setdefault(base.split(".")[0], d)
    res = {"missing_strong": defaultdict(list), "missing_weak": defaultdict(list),
           "absent_libs": sorted(absent), "unmapped_libs": set(), "checked": 0}
    for line in Path(imports_file).read_text().splitlines():
        lib, sym, kind = line.split("\t")
        path = by_short.get(lib)
        if path is None or not path.startswith(("/System/", "/usr/lib/")):
            if path is None:
                res["unmapped_libs"].add(lib)
            continue            # app-bundled (@rpath) library: not an OS question
        res["checked"] += 1
        if path in absent or sym not in visible(path):
            res["missing_" + kind][path].append(sym)
    res["unmapped_libs"] = sorted(res["unmapped_libs"])
    return res


if __name__ == "__main__":
    imp, dyl, tbd, absent_file = map(Path, sys.argv[1:5])
    absent = set(absent_file.read_text().split()) if absent_file.exists() else set()
    rx = Path(sys.argv[6]) if len(sys.argv) > 6 else None
    r = compute(imp, dyl, tbd, absent, rx)
    print(f"checked system imports: {r['checked']}  unmapped libs: {r['unmapped_libs']}")
    for kind in ("missing_strong", "missing_weak"):
        tot = sum(len(v) for v in r[kind].values())
        print(f"\n== {kind}: {tot}")
        for lib, syms in sorted(r[kind].items(), key=lambda kv: -len(kv[1])):
            print(f"  {len(syms):5d}  {lib}")
    out = Path(sys.argv[5]) if len(sys.argv) > 5 else None
    if out:
        with open(out, "w") as f:
            for kind in ("missing_strong", "missing_weak"):
                for lib, syms in sorted(r[kind].items()):
                    for s in sorted(syms):
                        f.write(f"{kind}\t{lib}\t{s}\n")
