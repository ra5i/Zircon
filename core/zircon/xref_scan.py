"""Find references to given addresses (e.g. GOT slots) in an arm64 Mach-O.

Deterministic, read-only. Finds:
  * code: ADRP Xn,page + LDR Xt,[Xn,#imm] / ADD Xd,Xn,#imm within a short window
  * data: 32-bit relative pointers (Swift metadata, relative indirect `|1`) in
    __TEXT const-like sections and __DATA_CONST, resolving to a target
Then maps each code reference to its containing function via LC_FUNCTION_STARTS,
and counts direct BL calls into each such function.
Limitations: does not follow computed/indirect references or register moves;
an empty result is not proof of no reference.
"""
from __future__ import annotations

import bisect
import sys

import lief
import numpy as np

lief.logging.disable()


def load(path):
    b = lief.MachO.parse(path).at(0)
    data = np.fromfile(path, dtype=np.uint8)
    return b, data


def section(b, seg, name):
    for s in b.sections:
        if s.segment_name == seg and s.name == name:
            return s
    return None


def code_refs(b, data, targets: dict[int, str], sect="__text"):
    t = section(b, "__TEXT", sect)
    if t is None:
        return []
    words = data[t.offset:t.offset + t.size].view("<u4")
    base = t.virtual_address
    adrp = np.nonzero((words & 0x9F000000) == 0x90000000)[0]
    w = words[adrp].astype(np.int64)
    immlo, immhi = (w >> 29) & 3, (w >> 5) & 0x7FFFF
    imm = (immhi << 2) | immlo
    imm = np.where(imm & (1 << 20), imm - (1 << 21), imm)
    pc = base + adrp.astype(np.int64) * 4
    page = (pc & ~0xFFF) + (imm << 12)
    pages = {a & ~0xFFF for a in targets}
    cand = adrp[np.isin(page, list(pages))]
    cpage = dict(zip(cand.tolist(), page[np.isin(page, list(pages))].tolist()))
    hits = []
    n = len(words)
    for i in cand.tolist():
        rd = int(words[i]) & 0x1F
        pg = cpage[i]
        for j in range(i + 1, min(i + 12, n)):
            ins = int(words[j])
            if (ins & 0xFFC00000) == 0xF9400000 and ((ins >> 5) & 0x1F) == rd:      # LDR Xt,[Xn,#imm*8]
                addr = pg + ((ins >> 10) & 0xFFF) * 8
            elif (ins & 0xFF800000) == 0x91000000 and ((ins >> 5) & 0x1F) == rd:    # ADD Xd,Xn,#imm
                addr = pg + ((ins >> 10) & 0xFFF)
            else:
                continue
            if addr in targets:
                hits.append((base + j * 4, addr))
            break
    return hits


def data_refs(b, data, targets: dict[int, str]):
    hits = []
    tset = set(targets)
    for s in b.sections:
        if s.segment_name not in ("__TEXT", "__DATA_CONST") or s.name in ("__text", "__stubs", "__got", "__auth_got"):
            continue
        if s.size < 4 or s.offset == 0:
            continue
        n = s.size // 4
        rel = data[s.offset:s.offset + n * 4].view("<i4").astype(np.int64)
        pos = s.virtual_address + np.arange(n, dtype=np.int64) * 4
        tgt = pos + rel
        tgt = np.where(tgt & 1, tgt - 1, tgt)               # relative-indirect uses low bit
        m = np.isin(tgt, list(tset))
        for p, x in zip(pos[m].tolist(), tgt[m].tolist()):
            hits.append((f"{s.segment_name},{s.name}", p, x))
    return hits


def function_starts(b, data):
    """Function start offsets (from image base). LC_FUNCTION_STARTS if present,
    else the compact unwind table (__TEXT,__unwind_info), which lists every
    function that has unwind info (stripped binaries keep it)."""
    fs = getattr(b, "function_starts", None)
    if fs is not None and len(fs.functions):
        return sorted(int(x) for x in fs.functions)
    u = section(b, "__TEXT", "__unwind_info")
    if u is None:
        return []
    raw = data[u.offset:u.offset + u.size].tobytes()
    import struct
    ver, ce_off, ce_n, p_off, p_n, idx_off, idx_n = struct.unpack_from("<7I", raw, 0)
    starts = set()
    for k in range(idx_n):
        f_off, sl_off, _ = struct.unpack_from("<3I", raw, idx_off + 12 * k)
        if sl_off == 0:
            continue
        kind = struct.unpack_from("<I", raw, sl_off)[0]
        if kind == 2:       # regular page
            e_off, e_n = struct.unpack_from("<HH", raw, sl_off + 4)
            for j in range(e_n):
                starts.add(struct.unpack_from("<I", raw, sl_off + e_off + 8 * j)[0])
        elif kind == 3:     # compressed page
            e_off, e_n = struct.unpack_from("<HH", raw, sl_off + 4)
            for j in range(e_n):
                w = struct.unpack_from("<I", raw, sl_off + e_off + 4 * j)[0]
                starts.add(f_off + (w & 0xFFFFFF))
    return sorted(starts)


def containing(starts, addr, base):
    i = bisect.bisect_right(starts, addr - base) - 1
    return base + starts[i] if i >= 0 else None


def bl_callers(b, data, func_addrs: set[int]):
    t = section(b, "__TEXT", "__text")
    func_addrs = set(func_addrs)
    words = data[t.offset:t.offset + t.size].view("<u4")
    base = t.virtual_address
    bl = np.nonzero(((words & 0xFC000000) == 0x94000000) | ((words & 0xFC000000) == 0x14000000))[0]   # BL or B (tail call)
    imm = (words[bl].astype(np.int64) & 0x3FFFFFF)
    imm = np.where(imm & (1 << 25), imm - (1 << 26), imm)
    dest = base + bl.astype(np.int64) * 4 + imm * 4
    m = np.isin(dest, list(func_addrs))
    out = {}
    for src, d in zip((base + bl[m].astype(np.int64) * 4).tolist(), dest[m].tolist()):
        out.setdefault(d, []).append(src)
    return out


if __name__ == "__main__":
    import json
    path, targets_json = sys.argv[1], sys.argv[2]
    entries = json.load(open(targets_json))["entries"]
    targets = {int(v["got_slots"][0], 16): k for k, v in entries.items()}
    b, data = load(path)
    base = b.imagebase
    starts = function_starts(b, data)
    ch = code_refs(b, data, targets)
    sh = code_refs(b, data, targets, "__stubs")
    stub = section(b, "__TEXT", "__stubs")
    stub_starts = {}
    for site, slot in sh:                          # stub = ADRP;LDR;BR (12 bytes)
        st = site - ((site - stub.virtual_address) % 12)
        stub_starts[st] = slot
    stub_callers = bl_callers(b, data, set(stub_starts))
    for st, srcs in stub_callers.items():
        for src in srcs:
            ch.append((src, stub_starts[st]))
    dh = data_refs(b, data, targets)
    funcs = {}
    for site, slot in ch:
        f = containing(starts, site, base)
        funcs.setdefault(f, set()).add(targets[slot])
    callers = bl_callers(b, data, set(funcs))
    result = {"function_starts_count": len(starts),
              "stubs": {hex(k): targets[v] for k, v in stub_starts.items()},
              "code_refs": [{"site": hex(s), "slot": hex(a), "symbol": targets[a],
                             "function": hex(containing(starts, s, base) or 0)} for s, a in ch],
              "data_refs": [{"section": sec, "site": hex(p), "slot": hex(x), "symbol": targets[x]} for sec, p, x in dh],
              "functions": {hex(f): {"symbols": sorted(v), "direct_bl_callers": [hex(c) for c in callers.get(f, [])]}
                            for f, v in funcs.items() if f}}
    print(json.dumps(result, indent=1))
