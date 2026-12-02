"""Collect the symbol imports of every launch image of an extracted .app.

Reads the import tables dyld itself uses (LC_DYLD_CHAINED_FIXUPS, or the
legacy LC_DYLD_INFO bind opcodes) with LIEF instead of `nm -m`, which can take
tens of minutes on very large Swift binaries.

Output per image, matching the format the other tools consume:
  <key>.imports  library-basename<TAB>symbol<TAB>strong|weak
  <key>.dylibs   one install name per line (load-command order)
where <key> is the image path with "/" replaced by "__" (see image_key).
Imports bound to the image itself or through flat lookup are recorded under
the pseudo-library "(self)" / "(flat)" so they are visible, not dropped.
"""
from __future__ import annotations

import plistlib
import sys
from pathlib import Path

import lief

lief.logging.disable()


def launch_images(app: Path) -> list[str]:
    info = plistlib.loads((app / "Info.plist").read_bytes())
    images = [info["CFBundleExecutable"]]
    for fw in sorted((app / "Frameworks").glob("*.framework")):
        p = fw / "Info.plist"
        exe = plistlib.loads(p.read_bytes()).get("CFBundleExecutable", fw.stem) if p.exists() else fw.stem
        images.append(f"Frameworks/{fw.name}/{exe}")
    images += [f"Frameworks/{d.name}" for d in sorted((app / "Frameworks").glob("*.dylib"))]
    return images


def image_imports(path: Path) -> tuple[list[str], list[tuple[str, str, str]]]:
    fat = lief.MachO.parse(str(path))
    if fat is None:
        raise ValueError(f"not a Mach-O: {path}")
    b = fat.take(lief.MachO.Header.CPU_TYPE.ARM64) or fat.at(0)
    # Library ordinals count only dependency commands; a dylib's own LC_ID_DYLIB
    # is listed by LIEF too and must be excluded or every ordinal shifts by one.
    dylibs = [lib.name for lib in b.libraries
              if lib.command != lief.MachO.LoadCommand.TYPE.ID_DYLIB]
    if b.has_dyld_chained_fixups:
        bindings = b.dyld_chained_fixups.bindings
    elif b.has_dyld_info:
        bindings = b.dyld_info.bindings
    else:
        bindings = []
    seen, out = set(), []
    for bi in bindings:
        if not bi.has_symbol:
            continue
        name = bi.symbol.name
        ordn = bi.library_ordinal
        if ordn > 0 and ordn <= len(dylibs):
            lib = dylibs[ordn - 1].rsplit("/", 1)[-1]
        elif ordn == 0:
            lib = "(self)"
        else:
            lib = "(flat)"
        kind = "weak" if getattr(bi, "weak_import", getattr(bi, "is_weak_import", False)) else "strong"
        key = (lib, name, kind)
        if key not in seen:
            seen.add(key)
            out.append(key)
    return dylibs, out


def image_key(img: str) -> str:
    """File-name key for an image path. Two images may share a basename
    (e.g. ChatGPT and Frameworks/ChatGPT.framework/ChatGPT), so use the path."""
    return img.replace("/", "__")


def collect(app: Path, out: Path) -> list[str]:
    out.mkdir(parents=True, exist_ok=True)
    images = launch_images(app)
    for img in images:
        dylibs, imps = image_imports(app / img)
        t = image_key(img)
        (out / f"{t}.dylibs").write_text("".join(d + "\n" for d in dylibs))
        (out / f"{t}.imports").write_text("".join(f"{a}\t{b}\t{c}\n" for a, b, c in imps))
    (out / "images.txt").write_text("".join(i + "\n" for i in images))
    return images


if __name__ == "__main__":
    imgs = collect(Path(sys.argv[1]), Path(sys.argv[2]))
    print(f"{Path(sys.argv[1]).name}: {len(imgs)} launch images")
