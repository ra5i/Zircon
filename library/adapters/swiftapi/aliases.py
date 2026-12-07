#!/usr/bin/env python3
"""Map the compat modules' exported Swift symbols to the Apple symbol names
they stand for, and emit stubs for the rest.

Usage: aliases.py <exports-of-built-dylib.txt> <targets.txt> <out-dir>

A target matches one of our symbols when both demangle to the same text after
our module names are replaced by Apple's (ZRSwiftUI -> SwiftUI, ...) and the
few explicit rewrites below are applied. Writes:
  aliases.txt  "<ours> <target>" pairs for ld -alias
  stubs.s      definitions for targets with no implementation:
               * method descriptors (Tq) of protocol requirements that iOS 16
                 does not have: absolute symbol 0, so the Swift runtime skips
                 those resilient witnesses (a null requirement is skipped);
               * functions and metadata accessors: report and trap;
               * descriptors / witness tables: zero-filled data.
  report.txt   what was done with every target.
"""
import re, subprocess, sys
from pathlib import Path

MODULES = {"ZRSwiftUI": "SwiftUI", "ZRUIKit": "UIKit", "ZRCharts": "Charts",
           "ZRFoundation": "Foundation", "ZRConcurrency": "Swift",
           "ZRObservation": "Observation", "ZRSynchronization": "Synchronization", "ZRDispatch": "Dispatch", "ZRStringProcessing": "_StringProcessing", "ZRWidgetKit": "WidgetKit", "ZRDeveloperToolsSupport": "DeveloperToolsSupport", "ZRAuthSwiftUI": "_AuthenticationServices_SwiftUI", "ZRAccessibility": "Accessibility"}

# (pattern on normalized demangled text, replacement)
REWRITES = [
    # UIHoverStyle.init(effect:shape:) is written as an NSObject convenience init.
    (r"^\(extension in UIKit\):__C\.NSObject\.init<A where A: UIKit\.UIHoverEffect>\(effect: A, shape: UIKit\.UIShape\?\) -> __C\.NSObject$",
     "(extension in UIKit):__C.UIHoverStyle.init<A where A: UIKit.UIHoverEffect>(effect: A, shape: UIKit.UIShape?) -> __C.UIHoverStyle"),
    # `any UITraitChangeRegistration` is returned as AnyObject (same representation).
    (r"^(\(extension in UIKit\):__C\.\w+\.registerForTraitChanges.*) -> Swift\.AnyObject$",
     r"\1 -> __C.UITraitChangeRegistration"),
    (r"^(dispatch thunk of UIKit\.UITraitChangeObservable\.registerForTraitChanges.*) -> Swift\.AnyObject$",
     r"\1 -> __C.UITraitChangeRegistration"),
    # AsyncIteratorProtocol.next(isolation:) dispatch thunk (see ConcurrencyCompat.swift).
    (r"^(async function pointer to )?\(extension in Swift\):Swift\.AsyncIteratorProtocol\._zrNext\(isolation: isolated Swift\.Actor\?, _: Swift\.UnsafeMutableRawPointer\?\) async throws -> A\.Element\?$",
     r"\1dispatch thunk of Swift.AsyncIteratorProtocol.next(isolation: isolated Swift.Actor?) async throws(A.Failure) -> A.Element?"),
]


def demangle(names):
    out = subprocess.run(["xcrun", "swift-demangle", "--compact"], input="\n".join(names),
                         capture_output=True, text=True, check=True).stdout.splitlines()
    assert len(out) == len(names)
    return out


def normalize(text):
    for ours, apple in MODULES.items():
        text = re.sub(rf"\b{ours}\b", apple, text)
    text = text.replace("SwiftUI.ZRColorResolved", "SwiftUI.Color.Resolved")
    text = text.replace("SwiftUI.ZRImageDynamicRange", "SwiftUI.Image.DynamicRange")
    text = text.replace("Dispatch.ZRSerialQueueAttributes", "(extension in Dispatch):__C.OS_dispatch_queue_serial.Attributes")
    text = text.replace("SwiftUI.ZRTextLayoutKey", "SwiftUI.Text.LayoutKey").replace("SwiftUI.ZRTextLayout", "SwiftUI.Text.Layout")
    for pat, rep in REWRITES:
        text = re.sub(pat, rep, text)
    return text


def main():
    exports, targets, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    ours = [s for s in exports.read_text().split() if s.startswith("_$s")]
    want = [l.strip() for l in targets.read_text().splitlines() if l.strip() and not l.startswith("#")]
    ours_dm = {normalize(d): s for s, d in zip(ours, demangle([s[1:] for s in ours]))}
    want_dm = demangle([s[1:] for s in want])

    aliases, stubs, report = [], [".section __TEXT,__text,regular,pure_instructions", ".p2align 2"], []
    data = [".section __DATA,__data", ".p2align 3"]
    for sym, dm in zip(want, want_dm):
        # A member Apple declares in the type's own module has no extension
        # context; ours is always an extension: "(extension in M):M.Type.member".
        alt = re.sub(r"^((?:async function pointer to )?(?:static )?)(\w+)\.", r"\1(extension in \2):\2.", dm, count=1)
        if dm not in ours_dm and alt in ours_dm:
            dm = alt
        # A member Apple declares with a `where` clause on the member itself
        # ("M.Type.f< where B == X>(...)") is ours in a constrained extension
        # ("(extension in M):M.Type< where B == X>.f(...)").
        alt2 = re.sub(r"^((?:async function pointer to )?(?:static )?)(\w+)\.([\w.]+)\.(\w+)(< where [^>]*>)\(",
                      r"\1(extension in \2):\2.\3\5.\4(", dm, count=1)
        if dm not in ours_dm and alt2 in ours_dm:
            dm = alt2
        # A class method's dispatch thunk has the method's calling convention:
        # an extension method implementing it can stand in for the thunk.
        m = re.match(r"^(async function pointer to )?dispatch thunk of (.*)$", dm)
        if dm not in ours_dm and m:
            inner = re.sub(r"^((?:static )?)(\w+)\.", r"\1(extension in \2):\2.", m.group(2), count=1)
            if (m.group(1) or "") + inner in ours_dm:
                dm = (m.group(1) or "") + inner
        if dm in ours_dm:
            if ours_dm[dm] != sym:                        # already defined under the Apple name
                aliases.append(f"{ours_dm[dm]} {sym}")
            report.append(f"implemented  {sym}  {dm}")
        elif re.search(r"(Tq|Tl|Tn|Tb)$", sym):
            # method / associated type / associated conformance / base conformance
            # descriptor of a requirement iOS 16 lacks: null, so resilient witness
            # tables skip it.
            stubs += [f".globl {sym}", f".set {sym}, 0"]
            report.append(f"absent-req   {sym}  {dm}")
        elif dm.startswith("async function pointer to "):
            # An async function pointer is a record {relative function, context
            # size}: point it at a trap that names the function.
            label, code = f"Lmsg_{len(stubs)}", f"Lcode_{len(stubs)}"
            stubs += [".section __TEXT,__const", ".p2align 2", f".globl {sym}", f"{sym}:",
                      f".long {code} - {sym}", ".long 64",
                      ".section __TEXT,__text,regular,pure_instructions", ".p2align 2",
                      f"{code}:", f"adrp x0, {label}@PAGE", f"add x0, x0, {label}@PAGEOFF",
                      "b _zircon_swiftapi_unimplemented",
                      ".section __TEXT,__cstring,cstring_literals", f'{label}: .asciz "{dm}"',
                      ".section __TEXT,__text,regular,pure_instructions", ".p2align 2"]
            report.append(f"trap-async   {sym}  {dm}")
        elif re.search(r"(descriptor|witness table|metadata for|metaclass|nominal type)", dm) and not dm.startswith("type metadata accessor"):
            data += [f".globl {sym}", f"{sym}:", ".space 64"]
            report.append(f"zero-data    {sym}  {dm}")
        else:
            label = f"Lmsg_{len(stubs)}"
            stubs += [f".globl {sym}", f"{sym}:", f"adrp x0, {label}@PAGE", f"add x0, x0, {label}@PAGEOFF",
                      "b _zircon_swiftapi_unimplemented",
                      ".section __TEXT,__cstring,cstring_literals", f'{label}: .asciz "{dm}"',
                      ".section __TEXT,__text,regular,pure_instructions", ".p2align 2"]
            report.append(f"trap         {sym}  {dm}")
    out.mkdir(parents=True, exist_ok=True)
    (out / "aliases.txt").write_text("\n".join(aliases) + "\n")
    (out / "stubs.s").write_text("\n".join(stubs + data) + "\n")
    (out / "report.txt").write_text("\n".join(report) + "\n")
    kinds = {}
    for line in report: kinds[line.split()[0]] = kinds.get(line.split()[0], 0) + 1
    print(" ".join(f"{k}={v}" for k, v in sorted(kinds.items())))


if __name__ == "__main__":
    main()
