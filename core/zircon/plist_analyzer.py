"""Property-list analysis.

Info.plist files: selected keys are reported with their exact raw value.
Interpretation is kept in a separate field. Other plists report only their
top-level key names and value types, never values, to avoid exporting
configuration secrets. Values under secret-looking keys are always masked
as "possible-secret-redacted".
"""
from __future__ import annotations

import datetime as _dt
import plistlib
import re
from pathlib import Path

INFO_KEYS = [
    "CFBundleIdentifier", "CFBundleExecutable", "CFBundleName", "CFBundleDisplayName",
    "CFBundleShortVersionString", "CFBundleVersion", "CFBundlePackageType",
    "MinimumOSVersion", "LSMinimumSystemVersion", "UIDeviceFamily",
    "UIRequiredDeviceCapabilities", "LSRequiresIPhoneOS", "UISupportedInterfaceOrientations",
    "UIBackgroundModes", "CFBundleURLTypes", "CFBundleDocumentTypes", "NSExtension",
    "DTPlatformVersion", "DTSDKName", "DTXcode", "DTXcodeBuild", "DTCompiler",
    "BuildMachineOSBuild", "CFBundleSupportedPlatforms", "NSAppTransportSecurity",
    "WKAppBoundDomains", "UIApplicationSceneManifest",
]
SECRET_RE = re.compile(r"(?i)(secret|token|password|passwd|api[_-]?key|client[_-]?key|private[_-]?key|auth)")
DEVICE_FAMILY = {1: "iPhone", 2: "iPad", 3: "Apple TV", 4: "Apple Watch", 6: "Mac Catalyst", 7: "Apple Vision"}


def _jsonable(v, depth=0):
    if depth > 12:
        return "<depth-limit>"
    if isinstance(v, dict):
        return {str(k): ("possible-secret-redacted" if SECRET_RE.search(str(k)) else _jsonable(x, depth + 1))
                for k, x in v.items()}
    if isinstance(v, list):
        return [_jsonable(x, depth + 1) for x in v]
    if isinstance(v, bytes):
        return {"bytes_len": len(v)}
    if isinstance(v, (_dt.datetime, _dt.date)):
        return v.isoformat()
    if isinstance(v, plistlib.UID):
        return {"uid": v.data}
    return v


def load_plist(path: Path):
    with open(path, "rb") as f:
        return plistlib.load(f)


def interpret_info(raw: dict) -> dict:
    out = {}
    fam = raw.get("UIDeviceFamily")
    if isinstance(fam, list):
        out["UIDeviceFamily"] = [DEVICE_FAMILY.get(x, f"unknown-{x}") for x in fam]
    if "NSExtension" in raw and isinstance(raw["NSExtension"], dict):
        out["extension_point"] = raw["NSExtension"].get("NSExtensionPointIdentifier")
    usage = sorted(k for k in raw if k.endswith("UsageDescription"))
    if usage:
        out["privacy_usage_keys"] = usage
    schemes = []
    for t in raw.get("CFBundleURLTypes", []) or []:
        if isinstance(t, dict):
            schemes += [s for s in t.get("CFBundleURLSchemes", []) if isinstance(s, str)]
    if schemes:
        out["url_scheme_count"] = len(schemes)
    return out


def analyze_info_plist(path: Path) -> dict:
    try:
        raw = load_plist(path)
    except Exception as ex:   # malformed plist is a finding, not a crash
        return {"status": f"parse-error: {ex.__class__.__name__}"}
    if not isinstance(raw, dict):
        return {"status": "not-a-dict"}
    selected = {k: _jsonable(raw[k]) for k in INFO_KEYS if k in raw}
    for k in raw:
        if k.endswith("UsageDescription"):
            selected[k] = _jsonable(raw[k])
    return {"status": "ok", "raw_selected": selected, "interpretation": interpret_info(raw),
            "all_keys": sorted(map(str, raw.keys()))}


def analyze_other_plist(path: Path) -> dict:
    try:
        raw = load_plist(path)
    except Exception as ex:
        return {"status": f"parse-error: {ex.__class__.__name__}"}
    if isinstance(raw, dict):
        keys = {str(k): type(v).__name__ for k, v in raw.items()}
        return {"status": "ok", "top_type": "dict", "key_types": keys,
                "possible_secret_keys": sorted(k for k in keys if SECRET_RE.search(k))}
    return {"status": "ok", "top_type": type(raw).__name__}
