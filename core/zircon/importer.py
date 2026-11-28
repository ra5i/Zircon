"""Safe import of .ipa / .app inputs.

The original input is only ever opened for reading. Extraction goes to a
unique per-hash working directory and every member is validated first:
absolute paths, `..` traversal, escaping symlinks, encrypted members,
case/Unicode collisions (APFS is case-insensitive by default) and
unreasonable expansion are rejected. Nothing is silently selected:
all `Payload/*.app` bundles are reported.
"""
from __future__ import annotations

import datetime as _dt
import json
import os
import posixpath
import shutil
import stat
import unicodedata
import zipfile
import zlib
from dataclasses import dataclass, field
from pathlib import Path

from . import ENGINE_VERSION
from .hashing import sha256_file

# Limits (generous for large apps; Instagram IPAs expand to ~1 GB).
MAX_MEMBERS = 500_000
MAX_TOTAL_UNCOMPRESSED = 16 * (1 << 30)   # 16 GiB
MAX_MEMBER_RATIO = 1000                    # uncompressed/compressed
RATIO_MIN_SIZE = 64 * (1 << 20)            # ratio check only for members >= 64 MiB
COPY_CHUNK = 1 << 20


class ImportError_(Exception):
    """Fatal import failure (archive rejected as a whole)."""


@dataclass
class ImportResult:
    source_path: str
    source_sha256: str
    source_size: int
    imported_at: str
    input_kind: str                       # "ipa" | "app"
    work_dir: str
    root_dir: str                         # extracted root (contains Payload/ for ipa)
    app_bundles: list[str] = field(default_factory=list)   # relative to root_dir
    warnings: list[str] = field(default_factory=list)
    skipped: list[dict] = field(default_factory=list)
    reused: bool = False
    provenance: str | None = None

    def to_dict(self) -> dict:
        return self.__dict__.copy()


def _now() -> str:
    return _dt.datetime.now(_dt.timezone.utc).isoformat(timespec="seconds")


def _collision_key(name: str) -> str:
    return unicodedata.normalize("NFC", name).casefold()


def _is_symlink(info: zipfile.ZipInfo) -> bool:
    return info.create_system == 3 and stat.S_ISLNK(info.external_attr >> 16)


def validate_member_name(name: str) -> str | None:
    """Return a reason string if the member path is unsafe, else None."""
    if not name:
        return "empty-name"
    if "\x00" in name:
        return "nul-in-name"
    if "\\" in name:
        return "backslash-in-name"
    if name.startswith("/") or (len(name) > 1 and name[1] == ":"):
        return "absolute-path"
    parts = name.rstrip("/").split("/")
    if any(p == ".." for p in parts):
        return "path-traversal"
    norm = posixpath.normpath(name)
    if norm.startswith("../") or norm == "..":
        return "path-traversal"
    return None


def _symlink_target_ok(member: str, target: str) -> bool:
    if not target or target.startswith("/") or "\x00" in target:
        return False
    base = posixpath.dirname(member.rstrip("/"))
    resolved = posixpath.normpath(posixpath.join(base, target))
    return not (resolved == ".." or resolved.startswith("../"))


def plan_extraction(zf: zipfile.ZipFile) -> tuple[list[zipfile.ZipInfo], list[dict], list[str]]:
    """Validate all members. Returns (accepted, skipped, warnings).

    Raises ImportError_ for archive-level rejections (bomb, too many members).
    """
    infos = zf.infolist()
    if len(infos) > MAX_MEMBERS:
        raise ImportError_(f"too-many-members: {len(infos)} > {MAX_MEMBERS}")
    total = 0
    accepted, skipped, warnings = [], [], []
    seen: dict[str, str] = {}
    link_keys = {_collision_key(i.filename.rstrip("/")) for i in infos if _is_symlink(i)}
    for info in infos:
        name = info.filename
        reason = validate_member_name(name)
        if reason is None:
            parts = name.rstrip("/").split("/")
            ancestors = {_collision_key("/".join(parts[:k])) for k in range(1, len(parts))}
            if ancestors & link_keys:
                reason = "path-through-symlink"
        if reason is None and info.flag_bits & 0x1:
            reason = "encrypted-member"
        if reason is None and _is_symlink(info):
            target = zf.read(info).decode("utf-8", "replace")
            if not _symlink_target_ok(name, target):
                reason = "symlink-escapes-root"
        if reason is None:
            parts = name.rstrip("/").split("/")
            for k in range(1, len(parts)):
                anc = "/".join(parts[:k])
                akey = _collision_key(anc)
                if akey in seen and seen[akey] != anc:
                    reason = f"case-or-unicode-collision-with:{seen[akey]}"
                    break
                seen.setdefault(akey, anc)
        if reason is None:
            key = _collision_key(name.rstrip("/"))
            if key in seen and seen[key] != name.rstrip("/"):
                reason = f"case-or-unicode-collision-with:{seen[key]}"
            elif key in seen and not info.is_dir():
                reason = "duplicate-member"
            else:
                seen[key] = name.rstrip("/")
        if reason is None and not info.is_dir():
            total += info.file_size
            if total > MAX_TOTAL_UNCOMPRESSED:
                raise ImportError_(f"expansion-too-large: > {MAX_TOTAL_UNCOMPRESSED} bytes")
            if (info.file_size >= RATIO_MIN_SIZE and
                    info.file_size > MAX_MEMBER_RATIO * max(info.compress_size, 1)):
                raise ImportError_(f"compression-ratio-too-high: {name}")
        if reason:
            skipped.append({"member": name, "reason": reason})
            warnings.append(f"skipped {name!r}: {reason}")
        else:
            accepted.append(info)
    return accepted, skipped, warnings


def _extract_member(zf: zipfile.ZipFile, info: zipfile.ZipInfo, root: Path) -> None:
    dest = root / info.filename
    # Defence in depth: resolved path must stay under root.
    if not str(dest.resolve(strict=False)).startswith(str(root.resolve()) + os.sep):
        raise ImportError_(f"resolved-outside-root: {info.filename}")
    if info.is_dir():
        dest.mkdir(parents=True, exist_ok=True)
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    if _is_symlink(info):
        os.symlink(zf.read(info).decode("utf-8"), dest)
        return
    written = 0
    with zf.open(info) as src, open(dest, "xb") as out:
        while True:
            b = src.read(COPY_CHUNK)
            if not b:
                break
            written += len(b)
            if written > info.file_size:
                raise ImportError_(f"member-larger-than-declared: {info.filename}")
            out.write(b)
    mode = (info.external_attr >> 16) & 0o777
    os.chmod(dest, (mode or 0o644) & 0o555)   # read-only, keep exec bits


def find_app_bundles(root: Path) -> list[str]:
    payload = root / "Payload"
    if not payload.is_dir():
        return []
    return sorted(str(p.relative_to(root)) for p in payload.iterdir()
                  if p.is_dir() and p.suffix == ".app")


def import_input(source: Path, work_base: Path, provenance: str | None = None) -> ImportResult:
    source = Path(source).resolve()
    if not source.exists():
        raise ImportError_(f"input-not-found: {source}")
    is_app = source.is_dir() and source.suffix == ".app"
    if source.is_dir() and not is_app:
        raise ImportError_("directory input must be a .app bundle")
    if is_app:
        # Hash a deterministic manifest of the bundle instead of an archive.
        import hashlib
        h = hashlib.sha256()
        size = 0
        for p in sorted(source.rglob("*")):
            if p.is_symlink():
                rel = p.relative_to(source).as_posix()
                h.update(rel.encode() + b"\0->" + os.readlink(p).encode() + b"\n")
            elif p.is_file():
                rel = p.relative_to(source).as_posix()
                h.update(rel.encode() + b"\0" + sha256_file(p).encode() + b"\n")
                size += p.stat().st_size
        digest = h.hexdigest()
    else:
        digest = sha256_file(source)
        size = source.stat().st_size
    work = Path(work_base) / digest
    res = ImportResult(str(source), digest, size, _now(), "app" if is_app else "ipa",
                       str(work), str(work / "extracted"))
    marker = work / "import.json"
    if marker.exists():
        prev = json.loads(marker.read_text())
        fields = set(ImportResult.__dataclass_fields__)
        if (prev.get("source_sha256") == digest and prev.get("complete")
                and prev.get("engine_version") == ENGINE_VERSION
                and set(prev) - {"complete", "engine_version"} == fields):
            prev["reused"] = True
            return ImportResult(**{k: v for k, v in prev.items() if k in fields})
        raise ImportError_(f"existing work dir from another engine version or incomplete; inspect/remove manually: {work}")
    if work.exists():
        raise ImportError_(f"incomplete previous work dir exists, inspect/remove manually: {work}")
    root = work / "extracted"
    root.mkdir(parents=True)
    if is_app:
        dest = root / "Payload" / source.name
        shutil.copytree(source, dest, symlinks=True)
    else:
        if not zipfile.is_zipfile(source):
            raise ImportError_("not-a-zip-archive")
        with zipfile.ZipFile(source) as zf:
            # Limits first; CRC is verified by zipfile while each accepted member is read.
            accepted, res.skipped, res.warnings = plan_extraction(zf)
            for info in accepted:
                try:
                    _extract_member(zf, info, root)
                except (zipfile.BadZipFile, zlib.error, EOFError) as ex:
                    raise ImportError_(f"crc-or-format-failure: {info.filename}: {ex}")
    # Post-check: every created symlink must resolve inside root.
    rroot = str(root.resolve()) + os.sep
    for p in root.rglob("*"):
        if p.is_symlink() and not (str(p.resolve(strict=False)) + os.sep).startswith(rroot):
            rel = str(p.relative_to(root))
            p.unlink()
            res.skipped.append({"member": rel, "reason": "symlink-resolves-outside-root"})
            res.warnings.append(f"removed symlink {rel!r}: resolves outside root")
    res.app_bundles = find_app_bundles(root)
    if len(res.app_bundles) != 1:
        res.warnings.append(f"expected exactly one Payload/*.app, found {len(res.app_bundles)}: {res.app_bundles}")
    res.provenance = provenance
    data = res.to_dict()
    data["complete"] = True
    data["engine_version"] = ENGINE_VERSION
    marker.write_text(json.dumps(data, indent=2))
    return res
