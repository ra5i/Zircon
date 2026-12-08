"""Zircon Remote wire framing, protocol 1 (probe stage: unauthenticated, view/diagnostic messages only).

Frame header, big-endian, 16 bytes:
    magic "ZR" | version u8 | kind u8 | epoch u32 | seq u32 | length u32
followed by `length` payload bytes. Control and media travel on separate streams, so a large media
frame cannot delay a control message. Every size is bounded and inbound data is untrusted.
"""
import json
import struct

MAGIC = b"ZR"
VERSION = 1
HEADER = struct.Struct(">2sBBIII")

HELLO, HELLO_ACK, ERROR, RELEASE_ALL = 1, 2, 3, 4
KINDS = {HELLO, HELLO_ACK, ERROR, RELEASE_ALL}
CONTROL_MAX = 64 * 1024
MEDIA_MAX = 8 * 1024 * 1024
MAX_CAPS = 32

# Capabilities this side implements. Required ones the peer names but we lack end the session.
SUPPORTED = {"probe.hello"}


class ProtocolError(Exception):
    pass


def pack(kind, epoch, seq, payload=b"", limit=CONTROL_MAX):
    if kind not in KINDS:
        raise ProtocolError(f"unknown frame kind {kind}")
    if len(payload) > limit:
        raise ProtocolError(f"payload {len(payload)} exceeds {limit}")
    return HEADER.pack(MAGIC, VERSION, kind, epoch, seq, len(payload)) + payload


class Reader:
    """Incremental frame parser for one stream. feed() returns complete frames."""

    def __init__(self, limit=CONTROL_MAX):
        self.limit, self.buf = limit, bytearray()

    def feed(self, data):
        self.buf += data
        frames = []
        while len(self.buf) >= HEADER.size:
            magic, version, kind, epoch, seq, length = HEADER.unpack_from(self.buf)
            if magic != MAGIC:
                raise ProtocolError("bad magic")
            if version != VERSION:
                raise ProtocolError(f"unsupported protocol version {version}")
            if kind not in KINDS:
                raise ProtocolError(f"unknown frame kind {kind}")
            if length > self.limit:
                raise ProtocolError(f"frame length {length} exceeds {self.limit}")
            end = HEADER.size + length
            if len(self.buf) < end:
                break
            frames.append((kind, epoch, seq, bytes(self.buf[HEADER.size:end])))
            del self.buf[:end]
        return frames


def hello(role, required=(), optional=()):
    body = {"proto": VERSION, "role": role, "required": sorted(required), "optional": sorted(optional)}
    return json.dumps(body, separators=(",", ":")).encode()


def parse_hello(payload):
    """Validate a peer hello. Unknown optional capabilities are ignored; unknown required ones fail."""
    try:
        body = json.loads(payload.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        raise ProtocolError("hello is not UTF-8 JSON") from None
    if not isinstance(body, dict) or body.get("proto") != VERSION:
        raise ProtocolError(f"hello protocol {body.get('proto') if isinstance(body, dict) else None!r} unsupported")
    role = body.get("role")
    if role not in ("phone", "mac"):
        raise ProtocolError(f"hello role {role!r} invalid")
    caps = {}
    for key in ("required", "optional"):
        v = body.get(key, [])
        if not isinstance(v, list) or len(v) > MAX_CAPS or not all(isinstance(c, str) and len(c) <= 64 for c in v):
            raise ProtocolError(f"hello {key} capabilities malformed")
        caps[key] = set(v)
    missing = caps["required"] - SUPPORTED
    if missing:
        raise ProtocolError(f"peer requires unsupported capabilities: {', '.join(sorted(missing))}")
    return {"role": role, "capabilities": sorted((caps["required"] | caps["optional"]) & SUPPORTED)}
