"""What must ZIRCON provide before an availability-override step is safe?

For each image of the app, every system import is resolved against the baseline
OS (the device's) and against each step OS. An import that resolves on the
step OS but not on the baseline is a requirement of that step: once the gate for
that version passes, the app may call it. Already-provided symbols (adapters)
are subtracted. Absent-on-baseline libraries are listed separately.
Approximation: an upper bound — not every requirement sits behind that step's
gate (some are gated higher), so a step's list contains all of its true needs.
"""
from __future__ import annotations

import collections
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from zircon.missing_symbols import parse_tbds, resolver  # noqa: E402


def os_view(tbd_dir, reexport_tsv, absent_file):
    ex, rx = parse_tbds(Path(tbd_dir))
    if reexport_tsv and Path(reexport_tsv).exists():
        for line in Path(reexport_tsv).read_text().splitlines():
            a, b = line.split("\t")
            rx[a].add(b)
    absent = set(Path(absent_file).read_text().split()) if Path(absent_file).exists() else set()
    return resolver(ex, rx), absent


def imports_of(imports_file, dylibs_file):
    by_short = {}
    for d in Path(dylibs_file).read_text().split():
        base = d.rsplit("/", 1)[-1]
        for k in (base, base.removesuffix(".dylib"), base.split(".")[0]):
            by_short.setdefault(k, d)
    for line in Path(imports_file).read_text().splitlines():
        lib, sym, kind = line.split("\t")
        path = by_short.get(lib)
        if path and path.startswith(("/System/", "/usr/lib/")):
            yield path, sym, kind


def compute(images: list[tuple[str, str, str]], baseline, steps: dict, provided: set[str]):
    base_vis, base_abs = baseline
    out = {}
    for name, (vis, absent) in steps.items():
        req = collections.defaultdict(set)
        libs_new = set()
        for img, impf, dylf in images:
            for path, sym, kind in imports_of(impf, dylf):
                if sym in provided:
                    continue
                on_base = path not in base_abs and sym in base_vis(path)
                on_step = path not in absent and sym in vis(path)
                if on_step and not on_base:
                    req[path].add(sym)
                    if path in base_abs:
                        libs_new.add(path)
        out[name] = {"total": sum(len(v) for v in req.values()),
                     "libraries_absent_on_baseline": sorted(libs_new),
                     "by_library": {k: sorted(v) for k, v in sorted(req.items(), key=lambda kv: -len(kv[1]))}}
    return out


if __name__ == "__main__":
    cfg = json.load(open(sys.argv[1]))
    A = Path(cfg["analysis"])
    baseline = os_view(A / cfg["baseline"]["tbd"], A / cfg["baseline"]["reexports"], A / cfg["baseline"]["absent"])
    steps = {k: os_view(A / v["tbd"], A / v["reexports"], A / v["absent"]) for k, v in cfg["steps"].items()}
    images = [(i, str(A / cfg["imports_dir"] / f"{i}.imports"), str(A / cfg["imports_dir"] / f"{i}.dylibs")) for i in cfg["images"]]
    provided = set()
    for f in cfg.get("provided_symbol_files", []):
        provided |= {l.strip() for l in open(f) if l.strip()}
    r = compute(images, baseline, steps, provided)
    json.dump(r, open(cfg["out"], "w"), indent=1)
    for k, v in r.items():
        print(f"== step {k}: {v['total']} APIs required; whole libraries absent on baseline: {v['libraries_absent_on_baseline']}")
        for lib, syms in list(v["by_library"].items())[:25]:
            print(f"   {len(syms):5d}  {lib}")
