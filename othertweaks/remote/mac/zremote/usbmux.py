"""Client for the macOS usbmuxd socket (libusbmuxd plist framing, protocol version 1).

Uses the system daemon at /var/run/usbmuxd; it never starts or replaces one. Replies are bounded
and parsed as untrusted input.
"""
import plistlib
import socket
import struct

SOCKET_PATH = "/var/run/usbmuxd"
HEADER = struct.Struct("<IIII")  # length (incl. header), version, message type, tag
VERSION = 1
MESSAGE_PLIST = 8
MAX_REPLY = 1 << 20
MAX_DEVICES = 64
CLIENT = {"ClientVersionString": "zremote-0.1", "ProgName": "zremote", "kLibUSBMuxVersion": 3}

RESULTS = {0: "ok", 1: "bad command", 2: "bad device", 3: "connection refused", 6: "bad version"}


class UsbmuxError(Exception):
    pass


def encode(payload, tag):
    body = plistlib.dumps(dict(CLIENT, **payload), fmt=plistlib.FMT_XML)
    return HEADER.pack(HEADER.size + len(body), VERSION, MESSAGE_PLIST, tag) + body


def decode_header(raw):
    length, version, kind, tag = HEADER.unpack(raw)
    if version != VERSION or kind != MESSAGE_PLIST:
        raise UsbmuxError(f"unexpected usbmux header version={version} type={kind}")
    if length < HEADER.size or length > MAX_REPLY:
        raise UsbmuxError(f"usbmux reply length {length} out of bounds")
    return length - HEADER.size, tag


def _recv_exact(sock, n):
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise UsbmuxError(f"usbmuxd closed the connection after {len(buf)} of {n} bytes")
        buf += chunk
    return bytes(buf)


def read_message(sock):
    size, tag = decode_header(_recv_exact(sock, HEADER.size))
    try:
        msg = plistlib.loads(_recv_exact(sock, size))
    except (plistlib.InvalidFileException, ValueError) as e:
        raise UsbmuxError(f"malformed usbmux plist: {e}") from None
    if not isinstance(msg, dict):
        raise UsbmuxError("usbmux reply is not a dictionary")
    return msg, tag


def device_summary(entry):
    """Reduce a usbmuxd device record to non-identifying fields (the serial/UDID is left out)."""
    props = entry.get("Properties") if isinstance(entry, dict) else None
    if not isinstance(props, dict) or not isinstance(entry.get("DeviceID"), int):
        raise UsbmuxError("malformed device record")
    return {
        "id": entry["DeviceID"],
        "connection": props.get("ConnectionType"),
        "product_id": props.get("ProductID"),
        "speed": props.get("ConnectionSpeed"),
    }


class Usbmux:
    def __init__(self, path=SOCKET_PATH, timeout=5.0):
        self.path, self.timeout, self.tag = path, timeout, 0

    def _open(self):
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(self.timeout)
        s.connect(self.path)
        return s

    def _request(self, sock, payload):
        self.tag += 1
        sock.sendall(encode(payload, self.tag))
        msg, tag = read_message(sock)
        if tag != self.tag:
            raise UsbmuxError(f"reply tag {tag} does not match request tag {self.tag}")
        return msg

    @staticmethod
    def _check(msg):
        if msg.get("MessageType") != "Result" or not isinstance(msg.get("Number"), int):
            raise UsbmuxError(f"unexpected usbmux reply: {msg.get('MessageType')!r}")
        if msg["Number"] != 0:
            n = msg["Number"]
            raise UsbmuxError(f"usbmuxd result {n} ({RESULTS.get(n, 'unknown')})")

    def list_devices(self):
        with self._open() as s:
            msg = self._request(s, {"MessageType": "ListDevices"})
        entries = msg.get("DeviceList")
        if not isinstance(entries, list) or len(entries) > MAX_DEVICES:
            raise UsbmuxError("ListDevices reply has no bounded DeviceList")
        return [device_summary(e) for e in entries]

    def listen(self):
        """Yield ('listening', None) once usbmuxd accepts, then ('attached', summary) / ('detached', id)."""
        s = self._open()
        try:
            self._check(self._request(s, {"MessageType": "Listen"}))
            yield "listening", None
            while True:
                msg, _ = read_message(s)
                kind = msg.get("MessageType")
                if kind == "Attached":
                    yield "attached", device_summary(msg)
                elif kind == "Detached" and isinstance(msg.get("DeviceID"), int):
                    yield "detached", msg["DeviceID"]
                else:
                    yield "other", kind
        finally:
            s.close()

    def connect(self, device_id, port):
        """Return a stream socket to TCP `port` on the device. usbmuxd expects the port in network order."""
        if not 0 < port < 65536:
            raise UsbmuxError(f"port {port} out of range")
        s = self._open()
        try:
            self._check(self._request(s, {"MessageType": "Connect", "DeviceID": device_id,
                                          "PortNumber": socket.htons(port)}))
        except BaseException:
            s.close()
            raise
        return s
