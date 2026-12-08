"""Zircon RC protocol 1 client: pairing, authenticated control, and the media stream."""
import hashlib
import hmac
import os
import secrets
import socket
import struct
import threading
import time
from pathlib import Path

from . import usbmux

PORT_CONTROL, PORT_MEDIA = 47101, 47102
HEADER = struct.Struct(">2sBBIII")
TAG = 16
(HELLO, HELLO_ACK, ERROR, RELEASE_ALL, AUTH, AUTH_OK, PING, PONG) = range(1, 9)
MEDIA_OPEN, FORMAT, VIDEO, KEYFRAME = 16, 17, 18, 19
TOUCH, KEY = 32, 33
DOWN, MOVE, UP, CANCEL = 0, 1, 2, 3
STATE = Path.home() / ".zircon-rc"


class RCError(Exception):
    pass


def _mac(key, *parts):
    return hmac.new(key, b"".join(parts), hashlib.sha256).digest()


def identity():
    """This Mac's client ID and pairing key (created on first use, mode 0600)."""
    STATE.mkdir(mode=0o700, exist_ok=True)
    f = STATE / "pairing"
    if not f.exists():
        fd = os.open(f, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        os.write(fd, (secrets.token_hex(16) + "\n" + secrets.token_hex(32) + "\n").encode())
        os.close(fd)
    cid, key = f.read_text().split()
    return cid, bytes.fromhex(key)


def _recv_exact(s, n):
    b = bytearray()
    while len(b) < n:
        d = s.recv(n - len(b))
        if not d:
            raise RCError("connection closed")
        b += d
    return bytes(b)


def recv_frame(s, limit):
    magic, ver, kind, epoch, seq, n = HEADER.unpack(_recv_exact(s, HEADER.size))
    if magic != b"ZR" or ver != 1 or n > limit:
        raise RCError("malformed frame")
    return kind, epoch, seq, _recv_exact(s, n)


def frame(kind, epoch, seq, payload):
    return HEADER.pack(b"ZR", 1, kind, epoch, seq, len(payload)) + payload


class Session:
    def __init__(self, mux, device):
        self.cid, key = identity()
        self.ctl = mux.connect(device, PORT_CONTROL)
        self.ctl.settimeout(10)
        nc = secrets.token_bytes(32)
        self.ctl.sendall(frame(HELLO, 0, 0, self.cid.encode() + nc))
        kind, _, _, p = recv_frame(self.ctl, 65536)
        if kind != HELLO_ACK or len(p) < 33:
            raise RCError("no Zircon RC service answered")
        if p[0] == 1:
            raise RCError("this Mac is not paired with the phone")
        np_, self.device_name = p[1:33], p[33:].decode(errors="replace")
        self.ctl.sendall(frame(AUTH, 0, 0, _mac(key, b"zrc-auth-mac", nc, np_, self.cid.encode())))
        kind, epoch, _, p = recv_frame(self.ctl, 65536)
        if kind != AUTH_OK or len(p) != 36 or not hmac.compare_digest(p[:32], _mac(key, b"zrc-auth-phone", nc, np_)):
            raise RCError("pairing rejected")
        self.epoch = struct.unpack(">I", p[32:])[0]
        self.skey = _mac(key, b"zrc-session", nc, np_)
        self.seq = 0
        self.lock = threading.Lock()
        self.media = mux.connect(device, PORT_MEDIA)
        e = struct.pack(">I", self.epoch)
        self.media.sendall(frame(MEDIA_OPEN, 0, 0, e + _mac(self.skey, b"zrc-media", e)))
        self.media.settimeout(5)

    def send(self, kind, body=b""):
        with self.lock:
            self.seq += 1
            hdr = HEADER.pack(b"ZR", 1, kind, self.epoch, self.seq, len(body))
            tag = _mac(self.skey, hdr, body)[:TAG]
            self.ctl.sendall(HEADER.pack(b"ZR", 1, kind, self.epoch, self.seq, len(body) + TAG) + body + tag)

    def touch(self, phase, finger, x, y):
        t = int(time.monotonic() * 1e6) & 0xFFFFFFFF
        self.send(TOUCH, struct.pack(">BBHHI", phase, finger, round(x * 65535), round(y * 65535), t))

    def key(self, page, usage, down):
        self.send(KEY, struct.pack(">HHB", page, usage, int(down)))

    def ping(self):
        self.send(PING, struct.pack(">Q", int(time.monotonic() * 1e6)))

    def close(self):
        for s in (self.ctl, self.media):
            try:
                s.close()
            except OSError:
                pass
