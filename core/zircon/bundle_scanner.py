"""Recursive .app bundle inventory.

Every file is listed. Types come from content magic first; an extension-only
match is reported with low confidence, and anything else stays "unknown".
Symlinks are recorded but never followed.
"""
from __future__ import annotations

import os
from pathlib import Path

from .hashing import sha256_file
from .macho import is_macho_magic, parse_macho

BUNDLE_KINDS = {".app": "app", ".framework": "framework", ".appex": "appex",
                ".bundle": "bundle"}

MAGIC = [
    (b"bplist00", "plist-binary"),
    (b"\x89PNG\r\n\x1a\n", "png"),
    (b"\xff\xd8\xff", "jpeg"),
    (b"GIF8", "gif"),
    (b"SQLite format 3\x00", "sqlite"),
    (b"BOMStore", "bom-store (asset catalog .car or similar)"),
    (b"PK\x03\x04", "zip"),
    (b"%PDF", "pdf"),
    (b"\x00\x01\x00\x00", "truetype-font"),
    (b"OTTO", "opentype-font"),
    (b"wOFF", "woff-font"),
    (b"ftyp", "iso-media"),          # checked at offset 4 below
    (b"RIFF", "riff (wav/webp)"),
    (b"ID3", "mp3"),
    (b"\xc6\x1f\xbc\x03", "hermes-bytecode"),
    (b"\x28\xb5\x2f\xfd", "zstd-compressed"),
    (b"\x1f\x8b", "gzip"),
]

EXT_GUESS = {
    ".strings": "strings", ".stringsdict": "plist (stringsdict)", ".json": "json",
    ".nib": "nib", ".storyboardc": "storyboard", ".js": "javascript", ".xml": "xml",
    ".txt": "text", ".html": "html", ".css": "css", ".car": "asset-catalog",
    ".mobileprovision": "provisioning-profile", ".xcprivacy": "privacy-manifest",
    ".lottie": "lottie", ".ttf": "truetype-font", ".otf": "opentype-font",
    ".mp4": "iso-media", ".mov": "iso-media", ".m4a": "iso-media", ".caf": "caf-audio",
    ".metallib": "metal-library", ".mom": "coredata-model", ".omo": "coredata-model",
    ".svg": "svg", ".yaml": "yaml", ".metal": "metal-source", ".fsh": "shader-source",
    ".vsh": "shader-source", ".aac": "aac-audio", ".pvr": "pvr-texture",
    ".bin": "binary-data", ".dat": "binary-data", ".pb": "protobuf?",
}


def detect_type(path: Path, head: bytes) -> tuple[str, str]:
    if is_macho_magic(head):
        return "mach-o", "high"
    for magic, name in MAGIC:
        if name == "iso-media":
            if head[4:8] == magic:
                return name, "high"
        elif head.startswith(magic):
            return name, "high"
    stripped = head.lstrip(b"\xef\xbb\xbf \t\r\n")
    if stripped.startswith(b"<?xml") and b"<!DOCTYPE plist" in head[:512] or stripped.startswith(b"<plist"):
        return "plist-xml", "high"
    if path.name == "CodeResources" and path.parent.name == "_CodeSignature":
        return "code-resources (plist)", "high"
    ext = path.suffix.lower()
    if ext in EXT_GUESS:
        return EXT_GUESS[ext], "low"
    if stripped[:1] in (b"{", b"["):
        return "json?", "low"
    return "unknown", "unknown"


def _bundle_kind(p: Path) -> str | None:
    if p.name == "_CodeSignature":
        return None
    kind = BUNDLE_KINDS.get(p.suffix)
    if kind == "app" and p.parent.name == "Watch":
        return "watch"
    if kind == "app" and p.parent.name == "AppClips":
        return "appclip"
    return kind


def scan_bundle(app_root: Path, rel_base: Path) -> dict:
    """Inventory a bundle. Paths are reported relative to rel_base."""
    files, bundles, warnings = [], [], []
    app_root = Path(app_root)
    for dirpath, dirnames, filenames in os.walk(app_root, followlinks=False):
        d = Path(dirpath)
        kind = _bundle_kind(d)
        if kind:
            bundles.append({"path": str(d.relative_to(rel_base)), "kind": kind,
                            "has_code_signature_dir": (d / "_CodeSignature").is_dir()})
        dirnames.sort()
        # Symlinked directories appear in dirnames but are not descended into.
        entries = sorted(filenames) + [n for n in dirnames if (d / n).is_symlink()]
        for name in entries:
            p = d / name
            rel = str(p.relative_to(rel_base))
            owner = _owner(p, app_root, rel_base)
            if p.is_symlink():
                files.append({"path": rel, "size": 0, "sha256": "0" * 64, "type": "symlink",
                              "type_confidence": "high", "is_macho": False,
                              "symlink_target": os.readlink(p), "owner_bundle": owner,
                              "status": "symlink-not-followed"})
                continue
            try:
                size = p.stat().st_size
                with open(p, "rb") as f:
                    head = f.read(512)
                digest = sha256_file(p)
            except OSError as ex:
                warnings.append(f"unreadable {rel}: {ex}")
                files.append({"path": rel, "size": 0, "sha256": "0" * 64, "type": "unreadable",
                              "type_confidence": "unknown", "owner_bundle": owner, "status": "error"})
                continue
            ftype, conf = detect_type(p, head)
            entry = {"path": rel, "size": size, "sha256": digest, "type": ftype,
                     "type_confidence": conf, "is_macho": ftype == "mach-o",
                     "executable_bit": bool(p.stat().st_mode & 0o111),
                     "owner_bundle": owner, "status": "ok"}
            if ftype == "mach-o":
                m = parse_macho(p)
                if "error" in m:
                    entry["status"] = f"macho-{m['error']}"
                    if "Java" in m["error"]:
                        entry.update(is_macho=False, type="java-class?", type_confidence="low")
                else:
                    entry["archs"] = [s.get("cpu") for s in m["slices"]]
                    entry["macho"] = m
                    cids = {s.get("cryptid") for s in m["slices"]}
                    entry["cryptid"] = max((c for c in cids if c is not None), default=None)
            files.append(entry)
    return {"files": files, "bundles": bundles, "warnings": warnings}


def _owner(p: Path, app_root: Path, rel_base: Path) -> str:
    for parent in p.parents:
        if _bundle_kind(parent):
            return str(parent.relative_to(rel_base))
        if parent == app_root:
            break
    return str(app_root.relative_to(rel_base))
