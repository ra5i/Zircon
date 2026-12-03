#!/usr/bin/env python3
"""Generate Swift declarations for SwiftUI (and Charts) APIs newer than iOS 16
from the SDK's symbol graphs, so ZirconSwiftAPICompat exports them under the
exact Apple names (aliases.py matches by demangled signature).

Bodies, by return type:
  * `some P` in an extension of protocol P (View, VisualEffect, Transition,
    ...), and `Self`: return self (the modifier has no effect on iOS 16);
  * Void: nothing; initializers of generated types: nothing (generated types
    carry no stored state);
  * values of types with a known neutral value (numbers 0, Bool false, empty
    String / Array / Dictionary, nil optionals, CGSize/CGRect/CGPoint zero,
    EdgeInsets()); generated types: their value-less init;
  * otherwise a call to zrUnavailable(), which stops with the API's name.

Usage: swiftui_gen.py <report.txt> <idx2.pkl> <out.swift> [--skip-file F]
"""
from __future__ import annotations

import pickle
import re
import sys
from collections import defaultdict

REPORT, IDX, OUT = sys.argv[1:4]
SKIP = set()
ADD = set()
if "--add-file" in sys.argv:
    ADD = set(open(sys.argv[sys.argv.index("--add-file") + 1]).read().split())
if "--skip-file" in sys.argv:
    SKIP = set(open(sys.argv[sys.argv.index("--skip-file") + 1]).read().split())

idx, rel = pickle.load(open(IDX, "rb"))
member_of = defaultdict(list)            # parent usr -> member usrs
parent_of = {}
requirement_of = defaultdict(list)       # protocol usr -> requirement usrs
conforms = defaultdict(set)              # type usr -> protocol names
for src, rs in rel.items():
    for kind, tgt, fb in rs:
        if kind in ("memberOf", "optionalRequirementOf"):
            member_of[tgt].append(src); parent_of[src] = tgt
        elif kind == "requirementOf":
            requirement_of[tgt].append(src); parent_of[src] = tgt; member_of[tgt].append(src)
        elif kind == "conformsTo":
            conforms[src].add((tgt, fb))


def is_new(u: str) -> bool:
    if u in idx and idx[u]["kind"] in TYPE_KINDS and "is_manual" in globals() and is_manual(u):
        return False
    v = idx.get(u, {}).get("ios")
    if not v:
        return False
    p = [int(x) for x in re.findall(r"\d+", str(v))][:2] + [0]
    return (p[0], p[1]) > (16, 1)


TYPE_KINDS = {"swift.struct": "struct", "swift.enum": "enum", "swift.class": "class", "swift.protocol": "protocol"}


def usr_of(sym: str):
    m = sym[1:] if sym.startswith("_") else sym
    m = m[2:] if m.startswith("$s") else m
    cands = ["s:" + m]
    for pat, rep in [(r"QOMQ$", ""), (r"MnZ?$", ""), (r"Ma$", ""), (r"MV$", ""), (r"WC$", ""), (r"TjTu$", ""),
                     (r"TqTu$", ""), (r"Tj$", ""), (r"Tq$", ""), (r"Tu$", ""), (r"Tl$", ""), (r"vgZ$", "vpZ"), (r"vsZ$", "vpZ"),
                     (r"vg$", "vp"), (r"vs$", "vp"), (r"vM$", "vp"), (r"ig$", "ip"), (r"is$", "ip"), (r"iM$", "ip"),
                     (r"N$", ""), (r"MfN$", "")]:
        if re.search(pat, m):
            cands.append("s:" + re.sub(pat, rep, m))
    out = []
    for c in cands:
        # The graph was extracted for iOS 26.5, where CGFloat is CoreFoundation's;
        # apps (and an iOS 16 build) mangle it as CoreGraphics.CGFloat.
        for c2 in (c, c.replace("12CoreGraphics7CGFloatV", "14CoreFoundation7CGFloatV")):
            out += [c2, c2.replace("s:7SwiftUI", "s:11SwiftUICore", 1)]
    for c in out:
        if c in idx:
            return c
    return None


REQS = {r for rs in requirement_of.values() for r in rs}
# Types written by hand in Sources/ZRSwiftUI (not Generated.swift): treated as provided.
import glob as _g, os as _o
MANUAL = set()
for _f in _g.glob(_o.path.join(_o.path.dirname(OUT), "*.swift")):
    if _f.endswith("Generated.swift"):
        continue
    _t = open(_f).read()
    MANUAL |= set(re.findall(r"public (?:struct|enum|protocol|class) (\w+)", _t))
MANUAL_NESTED = {"Text.Layout", "Text.Layout.Line", "Text.Layout.Run", "Text.Layout.RunSlice",
                 "BlurReplaceTransition.Configuration", "Text.LayoutKey", "Text.LayoutKey.AnchoredLayout", "Color.Resolved", "ViewAlignedScrollTargetBehavior.LimitBehavior"}
def is_manual(u):
    p = idx[u]["path"]
    return ".".join(p) in MANUAL_NESTED or (len(p) == 1 and p[0] in MANUAL)
STD_CONFORMANCES = {"Equatable", "Hashable", "CaseIterable", "Comparable", "Identifiable", "CustomStringConvertible"}

# ---- needed declarations -------------------------------------------------
need, conf_need = set(), defaultdict(set)
by_path = {}
for u, s in idx.items():
    if s["kind"] in TYPE_KINDS:
        by_path.setdefault(".".join(s["path"]), u)
for line in open(REPORT):
    p = line.rstrip("\n").split(None, 2)
    if len(p) < 3:
        continue
    kind, sym, dm = p
    # every target counts (the report also marks symbols this generator
    # produced earlier as implemented); hand-written duplicates are dropped by
    # the fixpoint loop's redeclaration errors.
    if not any(m in dm for m in ("SwiftUI", "Charts")):
        continue
    m = re.search(r"(?:protocol conformance descriptor|protocol witness table) for (?:<[^>]*> )?(?:\(extension in \w+\):)?(?:SwiftUI|Charts)\.([\w.]+)(?:<[^:]*>)? : (?:SwiftUI|Charts|Swift)\.(\w+)", dm)
    if m:
        t = by_path.get(m.group(1))
        if t:
            conf_need[t].add(m.group(2)); need.add(t)
        continue
    u = usr_of(sym)
    if u and u not in SKIP:
        need.add(u)

need |= ADD
# closure: parents of members that are new types
changed = True
while changed:
    changed = False
    for u in list(need):
        par = parent_of.get(u)
        if par and par in idx and idx[par]["kind"] in TYPE_KINDS and is_new(par) and par not in need:
            need.add(par); changed = True
# enums: all cases (case order fixes the enum's layout and case indices)
for u in list(need):
    if idx[u]["kind"] == "swift.enum":
        for m in member_of[u]:
            if idx.get(m, {}).get("kind") == "swift.enum.case":
                need.add(m)
# protocols declared here: all requirements and associated types
for u in list(need):
    if idx[u]["kind"] == "swift.protocol" and is_new(u):
        for r in requirement_of[u]:
            need.add(r)

def _skipped(u):
    while u:
        if u in SKIP:
            return True
        u = parent_of.get(u)
    return False
need = {u for u in need if not (idx[u]["kind"] in TYPE_KINDS and is_manual(u))
        and (idx[u]["kind"] in TYPE_KINDS or not _skipped(u))}

NEUTRAL = {
    "Bool": "false", "Int": "0", "Double": "0", "Float": "0", "CGFloat": "0", "String": '""', "TimeInterval": "0",
    "CGSize": ".zero", "CGRect": ".zero", "CGPoint": ".zero", "UnitPoint": ".center", "EdgeInsets": "EdgeInsets()",
    "Angle": ".zero", "Color": ".clear", "Text": 'Text("")', "AnyView": "AnyView(EmptyView())", "Edge.Set": "[]",
    "Axis.Set": "[]", "Visibility": ".automatic", "Animation": ".default", "Image": "Image(systemName: \"\")",
}


def decl_text(u: str) -> str:
    d = idx[u]["decl"].strip()
    d = re.sub(r"^(public |open )", "", d)
    return d


def generated_type_names():
    return {".".join(idx[u]["path"]) for u in need if idx[u]["kind"] in TYPE_KINDS and is_new(u)}


GEN_TYPES = generated_type_names()


def return_type(u: str) -> str | None:
    s = idx[u]
    fs = s.get("fsig")
    if fs and fs.get("returns") is not None:
        return "".join(f["spelling"] for f in fs["returns"]).strip() or "Void"
    m = re.search(r"\)\s*(?:async\s*)?(?:throws(?:\([^)]*\))?\s*)?->\s*(.+?)(\s+where .*)?$", s["decl"])
    if s["kind"] in ("swift.property", "swift.type.property"):
        m2 = re.search(r":\s*(.+?)\s*(\{.*\})?$", s["decl"])
        return m2.group(1).strip() if m2 else None
    if s["kind"] == "swift.subscript":
        m2 = re.search(r"->\s*(.+?)\s*(\{.*\})?$", s["decl"])
        return m2.group(1).strip() if m2 else None
    return m.group(1).strip() if m else "Void"


def value_for(t: str, parent_proto: str | None, owner: str) -> str:
    t = t.strip()
    if t in ("Void", "()"):
        return ""
    if t.startswith("some ") and parent_proto and t[5:].strip().split("<")[0] == parent_proto:
        return "self"
    if t == "Self":
        return "self"
    if t.endswith("?") or t.startswith("Optional<"):
        return "nil"
    if t.startswith("[") and ":" in t:
        return "[:]"
    if t.startswith("["):
        return "[]"
    base = t.split("<")[0]
    if base in NEUTRAL:
        return NEUTRAL[base]
    if base in GEN_TYPES or (owner and f"{owner}.{base}" in GEN_TYPES) or base in ("Self",):
        return f"{base}(_zr: ())"
    return None


# Real iOS 16 implementations for APIs that would otherwise trap (by symbol path).
IMPL = {
    "View.accessibilityHidden": "accessibilityHidden(hidden && isEnabled)",
    "ModifiedContent.accessibilityHidden": "accessibilityHidden(hidden && isEnabled)",
    "View.accessibilityHint": "accessibilityHint(hint)",
    "ModifiedContent.accessibilityHint": "accessibilityHint(hint)",
    "View.accessibilityValue": "accessibilityValue(valueDescription)",
    "ModifiedContent.accessibilityValue": "accessibilityValue(valueDescription)",
    "View.accessibilityLabel": "accessibilityLabel(label)",
    "View.accessibilityIdentifier": "accessibilityIdentifier(identifier)",
    "ModifiedContent.accessibilityIdentifier": "accessibilityIdentifier(identifier)",
    "View.accessibilityInputLabels": "accessibilityInputLabels(inputLabels)",
    "ModifiedContent.accessibilityInputLabels": "accessibilityInputLabels(inputLabels)",
    "AccessibilityTraits.isTabBar": ".isButton",
    "AccessibilityTraits.isToggle": ".isButton",
    "ButtonBorderShape.circle": ".capsule",
    "ContentShapeKinds.accessibility": ".interaction",
    "ContentTransition.numericText": ".numericText()",
    "Path.subtracting": "Path(cgPath.subtracting(other.cgPath, using: eoFill ? .evenOdd : .winding))",
    "Path.intersection": "Path(cgPath.intersection(other.cgPath, using: eoFill ? .evenOdd : .winding))",
    "Path.union": "Path(cgPath.union(other.cgPath, using: eoFill ? .evenOdd : .winding))",
    "RedactionReasons.invalidated": "RedactionReasons(rawValue: 1 << 2)",
    "ToolbarItemPlacement.topBarLeading": ".navigationBarLeading",
    "ToolbarItemPlacement.topBarTrailing": ".navigationBarTrailing",
    "KeyPress.modifiers": "[]",
    "Subview.containerValues": "ContainerValues()",
    "Color.resolve": "zrResolveColor(self, environment)",
    "Transaction.addAnimationCompletion": "DispatchQueue.main.asyncAfter(deadline: .now() + zrAnimationCompletionDelay) { completion() }",
}


def body_for(u: str, owner: str, parent_proto: str | None) -> str:
    s = idx[u]
    name = ".".join(s["path"])
    k = s["kind"]
    if k in ("swift.init",):
        return "{ }" if owner in GEN_TYPES else None
    rt = return_type(u)
    v = value_for(rt or "Void", parent_proto, owner)
    unavailable = f'zrUnavailable("{name}")'
    key = name.split("(")[0]
    if key in IMPL:
        if k in ("swift.property", "swift.type.property"):
            return "{ get { " + IMPL[key] + " } }"
        return "{ " + IMPL[key] + " }"
    if k in ("swift.property", "swift.type.property", "swift.subscript"):
        get = v if v is not None else unavailable
        settable = "{ get set }" in s["decl"] or "set }" in s["decl"]
        return "{ get { " + get + " } " + ("set { } " if settable else "") + "}"
    if k in ("swift.func", "swift.method", "swift.type.method", "swift.func.op"):
        if v == "":
            return "{ }"
        return "{ " + (v if v is not None else unavailable) + " }"
    return None


def clean_member_decl(u: str) -> str:
    d = decl_text(u)
    d = re.sub(r"@backDeployed\([^)]*\)\s*", "", d)
    d = re.sub(r"@_alwaysEmitIntoClient\s*", "", d)
    d = re.sub(r"\b(static |class )?let\b", lambda m: (m.group(1) or "") + "var", d, count=1)
    d = re.sub(r"\s*\{\s*(get|set|mutating get|nonmutating set)[^}]*\}\s*$", "", d)   # property accessors
    return d


out = ['// GENERATED by gen/swiftui_gen.py from the SDK symbol graphs. Do not edit.',
       '// iOS 17/18 SwiftUI / Charts API for iOS 16 (see the generator for body rules).',
       "import SwiftUI", "import ZRObservation", "",
       "@inline(never) func zrUnavailable<T>(_ api: StaticString) -> T {",
       '    fatalError("ZIRCON: \\(api) is not available on this iOS version")',
       "}", ""]

# types
emitted = set()


def type_header(u: str, nested_in_generated: bool) -> str:
    s = idx[u]
    kw = TYPE_KINDS[s["kind"]]
    d = decl_text(u)
    # strip leading attributes/keywords up to the kind keyword
    m = re.search(rf"\b{kw}\b\s+(\w+)(<[^>]*>)?(.*)$", d)
    name, gen, rest = m.group(1), m.group(2) or "", m.group(3) or ""
    inherit = set()
    mm = re.match(r"\s*:\s*([^{]*?)(\s+where .*)?$", rest)
    where = ""
    if mm:
        inherit |= {x.strip() for x in mm.group(1).split(",") if x.strip()}
        where = mm.group(2) or ""
    else:
        mw = re.match(r"\s*(where .*)$", rest)
        where = (" " + mw.group(1)) if mw else ""
    inherit |= conf_need.get(u, set())
    inherit = {x for x in inherit if x in STD_CONFORMANCES or x in ("View", "ViewModifier")}
    for tgt, fb in conforms.get(u, ()):
        nm = (fb or "").split(".")[-1]
        if nm in STD_CONFORMANCES:
            inherit.add(nm)
    inherit -= {"Copyable", "Escapable", "~Copyable", "~Escapable", "BitwiseCopyable", "Sendable"}
    head = f"public {kw} {name}{gen}"
    if inherit:
        head += ": " + ", ".join(sorted(inherit))
    return head + where


def emit_type(u: str, indent: str = ""):
    if u in emitted:
        return
    emitted.add(u)
    s = idx[u]
    kw = TYPE_KINDS[s["kind"]]
    if u in SKIP:
        # minimal form: other generated signatures refer to the type
        m = re.search(rf"\b{kw}\b\s+(\w+)(<[^>]*>)?", decl_text(u))
        gen = re.sub(r"\s*:[^,>]*", "", m.group(2) or "")      # drop generic constraints
        body = "public init(_zr: ()) {}" if kw in ("struct", "class") else ("case _zrUnknown" if kw == "enum" else "")
        out.append(f"{indent}// usr: {u}  (minimal)")
        out.append(f"{indent}public {kw} {m.group(1)}{gen} {{ {body} }}")
        return
    lines = [indent + f"// usr: {u}", indent + type_header(u, False) + " {"]
    inner = indent + "    "
    if kw == "struct":
        lines.append(inner + "public init(_zr: ()) {}")
    if kw == "class":
        lines.append(inner + "public init(_zr: ()) {}")
    conf = conf_need.get(u, set())
    head = type_header(u, False)
    if kw in ("struct", "enum", "class"):
        if re.search(r"\bView\b", head):
            lines.append(inner + "public var body: some View { EmptyView() }")
        if re.search(r"\bViewModifier\b", head):
            lines.append(inner + "public func body(content: Content) -> some View { content }")
    members = requirement_of[u] if kw == "protocol" else member_of[u]
    for m in sorted(set(members)):
        if m not in need or m in emitted:
            continue
        if kw != "protocol" and m in REQS:
            continue
        mk = idx[m]["kind"]
        if mk in TYPE_KINDS:
            if is_new(m):
                sub = emit_type_lines(m, inner)
                lines += sub
            continue
        if mk == "swift.enum.case":
            lines.append(inner + decl_text(m).replace("case ", "case ", 1)); emitted.add(m); continue
        if kw == "protocol":
            lines.append(inner + f"// usr: {m}")
            d = clean_member_decl(m)
            if mk == "swift.associatedtype":
                lines.append(inner + d)
            elif mk in ("swift.property", "swift.type.property", "swift.subscript"):
                acc = "{ get set }" if ("set" in idx[m]["decl"].split("{")[-1]) else "{ get }"
                lines.append(inner + d + " " + acc)
            else:
                lines.append(inner + d)
            emitted.add(m); continue
        if idx[m]["kind"] == "swift.func.op" and idx[m]["path"][-1] in ("==(_:_:)", "!=(_:_:)", "<(_:_:)"):
            continue                                     # synthesized from the conformance
        b = body_for(m, ".".join(s["path"]), None)
        if b is None:
            continue
        lines.append(inner + f"// usr: {m}")
        lines.append(inner + "public " + clean_member_decl(m) + " " + b); emitted.add(m)
    lines.append(indent + "}")
    out.extend(lines)


def emit_type_lines(u, indent):
    saved = len(out)
    emit_type(u, indent)
    block = out[saved:]
    del out[saved:]
    return block


# top-level new types (parents not new) first
for u in sorted(need):
    s = idx[u]
    if s["kind"] in TYPE_KINDS and is_new(u):
        par = parent_of.get(u)
        if par and par in idx and is_new(par):
            continue                                   # emitted inside its parent
        if par and par in idx and idx[par]["kind"] in TYPE_KINDS:
            out.append(f"extension {'.'.join(idx[par]['path'])} {{")
            out.extend(emit_type_lines(u, "    "))
            out.append("}")
        else:
            emit_type(u)
        out.append("")

# members of existing types / protocol extensions
groups = defaultdict(list)
for u in sorted(need):
    if u in emitted or idx[u]["kind"] in TYPE_KINDS or idx[u]["kind"] == "swift.enum.case":
        continue
    par = parent_of.get(u)
    if not par or par not in idx:
        continue
    if idx[par]["kind"] in TYPE_KINDS and idx[par]["kind"] != "swift.protocol" and is_manual(par):
        continue                                   # hand-written concrete types own their members
    ext = idx[u].get("ext") or {}
    cons = ext.get("constraints") or []
    where = []
    for c in cons:
        if c.get("lhs") == "Self":
            continue
        op = ":" if c["kind"] == "conformance" or c["kind"] == "superclass" else "=="
        where.append(f"{c['lhs']} {op} {c['rhs']}")
    groups[(".".join(idx[par]["path"]), idx[par]["kind"], tuple(where))].append(u)
for (pname, pkind, where), members in sorted(groups.items()):
    proto = pname if pkind == "swift.protocol" else None
    out.append(f"extension {pname}" + (" where " + ", ".join(where) if where else "") + " {")
    for m in members:
        b = body_for(m, pname, proto)
        if b is None:
            continue
        out.append(f"    // usr: {m}")
        out.append("    public " + clean_member_decl(m) + " " + b)
        emitted.add(m)
    out.append("}")
    out.append("")

text = "\n".join(out) + "\n"
text = re.sub(r"\bText\.LayoutKey\b", "ZRTextLayoutKey", text)
text = re.sub(r"\bColor\.Resolved\b", "ZRColorResolved", text)
text = re.sub(r"\bText\.Layout\b", "ZRTextLayout", text)      # hand-written as ZRTextLayout
open(OUT, "w").write(text)
print(f"needed {len(need)} declarations; emitted {len(emitted)}; generated types {len(GEN_TYPES)}")
