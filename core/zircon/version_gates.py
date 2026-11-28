"""Inventory OS-version gates (`if #available` / `@available` checks) in an arm64 Mach-O.

Swift/Clang compile `#available(iOS X.Y.Z, *)` into a call to compiler-rt's
`__isPlatformVersionAtLeast(platform, major, minor, subminor)` (statically
linked, so stripped binaries have no name for it). We find that helper as the
function that loads the `_availability_version_check` GOT slot, follow any
thin wrappers, then read constant arguments (MOVZ w0..w3) before each call.
v0.2: use `--thunks` (gate_thunks), the reliable method; inventory() is the v0.1
heuristic and undercounts (ZIR-BUG-0005). Read-only. Limits: arguments not set by MOVZ in the 12 instructions before the
call are reported as unknown; inlined checks are not found.
"""
from __future__ import annotations

import collections
import json
import sys

import lief
import numpy as np

from zircon.xref_scan import bl_callers, code_refs, containing, function_starts, load, section

lief.logging.disable()


def got_slot(b, name: str) -> int | None:
    for bi in b.dyld_chained_fixups.bindings:
        if bi.has_symbol and bi.symbol.name == name:
            return bi.address
    return None


def movz_args(words, idx: int, window: int = 12) -> dict[int, int | None]:
    """Last MOVZ/MOV-imm into w0..w3 before instruction idx (stop at another call)."""
    got: dict[int, int | None] = {}
    for j in range(idx - 1, max(idx - window, -1), -1):
        ins = int(words[j])
        if (ins & 0xFC000000) in (0x94000000,):            # earlier BL: stop
            break
        if (ins & 0x7F800000) == 0x52800000:               # MOVZ (32/64), hw=0
            rd, imm, hw = ins & 0x1F, (ins >> 5) & 0xFFFF, (ins >> 21) & 3
            if rd <= 3 and rd not in got and hw == 0:
                got[rd] = imm
        elif (ins & 0x7FE0FFE0) == 0x2A0003E0:              # MOV wd, wzr? (orr wd, wzr, wm)
            rd, rm = ins & 0x1F, (ins >> 16) & 0x1F
            if rd <= 3 and rd not in got and rm == 31:
                got[rd] = 0
        if len(got) == 4:
            break
    return {r: got.get(r) for r in range(4)}


def inventory(path: str) -> dict:
    b, data = load(path)
    base = b.imagebase
    starts = function_starts(b, data)
    slot = got_slot(b, "__availability_version_check")
    if slot is None:
        return {"error": "no _availability_version_check import"}
    refs = code_refs(b, data, {slot: "avc"})
    helpers = sorted({containing(starts, s, base) for s, _ in refs})
    t = section(b, "__TEXT", "__text")
    words = data[t.offset:t.offset + t.size].view("<u4")
    tb = t.virtual_address
    # The helper is wrapped (__isPlatformVersionAtLeast / __isOSVersionAtLeast);
    # take the functions that call it as entry points, and also every branch
    # island (ADRP x16; ADD x16; BR x16) that jumps to an entry point.
    inner = bl_callers(b, data, set(helpers))
    entries = set(helpers) | {containing(starts, s, base) for v in inner.values() for s in v}
    isl = code_refs(b, data, {e: "" for e in entries})
    island_of = {}
    for site, tgt in isl:
        i = (site - tb) // 4
        if (int(words[i + 1]) & 0xFFFFFC1F) == 0xD61F0000:     # BR xN right after the ADD
            island_of[site - 4] = tgt
    # Follow chains: a plain `B target` (not BL) that is itself jumped to is an
    # island; iterate to a fixed point, collecting only BL call sites.
    targets = entries | set(island_of)
    real_calls = collections.defaultdict(list)
    seen = set()
    while targets - seen:
        new = targets - seen
        seen |= new
        c = bl_callers(b, data, new)
        for tgt, srcs in c.items():
            for src in srcs:
                ins = int(words[(src - tb) // 4])
                if (ins & 0xFC000000) == 0x94000000:          # BL: a real call
                    real_calls[tgt].append(src)
                else:                                          # B: possible island/thunk
                    targets.add(src)
    callers = real_calls
    sites = []
    for h, srcs in callers.items():
        for s in srcs:
            a = movz_args(words, (s - tb) // 4)
            sites.append({"site": s, "helper": h, "platform": a[0], "major": a[1], "minor": a[2], "sub": a[3]})
    by_ver = collections.Counter()
    for x in sites:
        if x["platform"] in (2, None) and x["major"] is not None:
            by_ver[f"{x['major']}.{x['minor'] if x['minor'] is not None else '?'}"] += 1
        else:
            by_ver[f"platform={x['platform']} {x['major']}.{x['minor']}"] += 1
    return {"helpers": [hex(h) for h in helpers], "entries": [hex(e) for e in sorted(entries)],
            "islands": {hex(k): hex(v) for k, v in island_of.items()}, "avc_refs": [hex(s) for s, _ in refs],
            "call_sites": len(sites), "by_version": dict(sorted(by_ver.items(), key=lambda kv: -kv[1])),
            "sites": [{**x, "site": hex(x["site"]), "helper": hex(x["helper"]),
                       "function": hex(containing(starts, x["site"], base) or 0)} for x in sites]}


def gate_thunks(path: str) -> dict:
    """Reliable method (v0.2): availability checks compile to outlined thunks
    `mov w0,#platform; mov w1,#major; mov w2,#minor; mov w3,#sub; b helper`.
    Find them by pattern and count BL/B call sites per version."""
    b, data = load(path)
    t = section(b, "__TEXT", "__text")
    w = data[t.offset:t.offset + t.size].view("<u4").astype(np.int64)
    tb = t.virtual_address
    mz = lambda rd: (w & 0xFFE0001F) == (0x52800000 | rd)
    m = mz(0)[:-4] & mz(1)[1:-3] & mz(2)[2:-2] & mz(3)[3:-1] & ((w[4:] & 0xFC000000) == 0x14000000)
    out = {}
    idx = np.nonzero(m)[0]
    thunks = {}
    for i in idx.tolist():
        plat, maj, mnr, sub = ((int(w[i + k]) >> 5) & 0xFFFF for k in range(4))
        thunks[tb + 4 * i] = (plat, maj, mnr, sub)
    calls = bl_callers(b, data, set(thunks))
    by = collections.defaultdict(lambda: {"thunks": 0, "call_sites": 0})
    for th, (plat, maj, mnr, sub) in thunks.items():
        k = f"{'iOS' if plat == 2 else 'platform' + str(plat)} {maj}.{mnr}" + (f".{sub}" if sub else "")
        by[k]["thunks"] += 1
        by[k]["call_sites"] += len(calls.get(th, []))
    return {"method": "outlined-thunk pattern", "gates": dict(by),
            "total_call_sites": sum(v["call_sites"] for v in by.values())}


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--thunks":
        print(json.dumps(gate_thunks(sys.argv[2]), indent=1))
        sys.exit(0)
    r = inventory(sys.argv[1])
    out = sys.argv[2] if len(sys.argv) > 2 else None
    if out:
        json.dump(r, open(out, "w"), indent=1)
    print(json.dumps({k: r[k] for k in r if k != "sites"}, indent=1))
