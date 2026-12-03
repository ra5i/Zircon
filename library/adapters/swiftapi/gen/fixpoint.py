#!/usr/bin/env python3
"""Run swiftui_gen.py, type-check ZRSwiftUI, and repeat until it compiles:
  * "'X' is only available in iOS N or newer"  -> declare X as well (add);
  * any other error inside a generated declaration -> leave that declaration
    out (skip); it stays a trapping stub in ZirconSwiftAPICompat.
Writes Sources/ZRSwiftUI/Generated.swift and gen/skip.txt / gen/add.txt.

Usage: fixpoint.py <report.txt> <idx2.pkl> <mods-dir> [max-rounds]
"""
import pickle, re, subprocess, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
REPORT, IDX, MODS = sys.argv[1:4]
ROUNDS = int(sys.argv[4]) if len(sys.argv) > 4 else 40
OUT = ROOT / "Sources/ZRSwiftUI/Generated.swift"
SKIP, ADD = HERE / "skip.txt", HERE / "add.txt"
for f in (SKIP, ADD):
    f.touch()
idx, _ = pickle.load(open(IDX, "rb"))
by_name = {}
for u, s in idx.items():
    if s["kind"] in ("swift.struct", "swift.enum", "swift.class", "swift.protocol", "swift.typealias"):
        by_name.setdefault(".".join(s["path"]), u)

sdk = subprocess.run(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], capture_output=True, text=True).stdout.strip()
for rnd in range(1, ROUNDS + 1):
    subprocess.run([sys.executable, str(HERE / "swiftui_gen.py"), REPORT, IDX, str(OUT),
                    "--skip-file", str(SKIP), "--add-file", str(ADD)], check=True, capture_output=True)
    lines = OUT.read_text().splitlines()
    cmd = ["xcrun", "swiftc", "-typecheck", "-target", "arm64-apple-ios16.1-simulator", "-sdk", sdk,
           "-parse-as-library", "-enable-library-evolution", "-diagnostic-style", "llvm", "-module-name", "ZRSwiftUI", "-I", MODS,
           *sorted(str(p) for p in (ROOT / "Sources/ZRSwiftUI").glob("*.swift"))]
    r = subprocess.run(cmd, capture_output=True, text=True)
    allout = r.stderr.splitlines()
    errs = [l for l in allout if ": error:" in l]
    # a hand-written declaration clashing with a generated one: the note
    # "previously declared here" / "found this candidate" names the generated line
    for i, l in enumerate(allout):
        if ": error:" in l and "Generated.swift" not in l and ("redeclaration" in l or "ambiguous" in l):
            for nl in allout[i + 1:i + 8]:
                if ": note:" in nl and "Generated.swift" in nl:
                    errs.append(nl.replace(": note:", ": error:"))
    if not errs:
        print(f"round {rnd}: compiles")
        break
    skip, add = set(SKIP.read_text().split()), set(ADD.read_text().split())
    n_skip, n_add = len(skip), len(add)
    for e in errs:
        m = re.match(r"(.*?):(\d+):\d+: error: (.*)", e)
        if not m:
            continue
        path, ln, msg = m.group(1), int(m.group(2)), m.group(3)
        if not path.endswith("Generated.swift"):
            continue
        av = re.search(r"'([\w.]+)' is only available in iOS", msg)
        if av and av.group(1) in by_name:
            add.add(by_name[av.group(1)])
            continue
        for i in range(ln - 1, -1, -1):
            mm = re.search(r"// usr: (\S+)", lines[i])
            if mm:
                skip.add(mm.group(1))
                break
    SKIP.write_text("\n".join(sorted(skip)) + "\n")
    ADD.write_text("\n".join(sorted(add)) + "\n")
    print(f"round {rnd}: {len(errs)} errors; skip {n_skip}->{len(skip)}; add {n_add}->{len(add)}")
    if len(skip) == n_skip and len(add) == n_add:
        print("no progress; first errors:")
        print("\n".join(errs[:15]))
        break
