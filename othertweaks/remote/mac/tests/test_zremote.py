"""zremote: usbmux framing and Zircon Remote protocol parsing. A local fake daemon stands in for
usbmuxd here; it is a test fixture, not device evidence."""
import os
import plistlib
import socket
import struct
import sys
import tempfile
import threading
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from zremote import protocol, usbmux  # noqa: E402


class FakeDaemon:
    """Answers each connection with the scripted replies, recording requests."""

    def __init__(self, replies):
        self.dir = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.dir.name, "mux")
        self.replies, self.requests = list(replies), []
        self.srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.srv.bind(self.path)
        self.srv.listen(1)
        self.thread = threading.Thread(target=self._serve, daemon=True)
        self.thread.start()

    def _serve(self):
        conn, _ = self.srv.accept()
        with conn:
            raw = conn.recv(usbmux.HEADER.size)
            size, tag = usbmux.decode_header(raw)
            body = b""
            while len(body) < size:
                body += conn.recv(size - len(body))
            self.requests.append(plistlib.loads(body))
            for r in self.replies:
                conn.sendall(r(tag) if callable(r) else r)

    def close(self):
        self.srv.close()
        self.dir.cleanup()


def reply(obj, tag=None):
    def make(req_tag):
        body = plistlib.dumps(obj)
        return usbmux.HEADER.pack(16 + len(body), 1, 8, req_tag if tag is None else tag) + body
    return make


DEVICE = {"DeviceID": 7, "MessageType": "Attached",
          "Properties": {"ConnectionType": "USB", "ProductID": 4776, "SerialNumber": "SECRET", "DeviceID": 7}}


class UsbmuxTests(unittest.TestCase):
    def run_daemon(self, replies):
        d = FakeDaemon(replies)
        self.addCleanup(d.close)
        return d

    def test_request_framing(self):
        raw = usbmux.encode({"MessageType": "ListDevices"}, 5)
        length, version, kind, tag = struct.unpack("<IIII", raw[:16])
        self.assertEqual((length, version, kind, tag), (len(raw), 1, 8, 5))
        body = plistlib.loads(raw[16:])
        self.assertEqual(body["MessageType"], "ListDevices")
        self.assertEqual(body["ProgName"], "zremote")

    def test_list_devices_hides_serial(self):
        d = self.run_daemon([reply({"DeviceList": [DEVICE]})])
        devs = usbmux.Usbmux(d.path).list_devices()
        self.assertEqual(devs, [{"id": 7, "connection": "USB", "product_id": 4776, "speed": None}])
        self.assertNotIn("SECRET", repr(devs))

    def test_connect_sends_port_in_network_order(self):
        d = self.run_daemon([reply({"MessageType": "Result", "Number": 0})])
        usbmux.Usbmux(d.path).connect(7, 0x1F90).close()
        self.assertEqual(d.requests[0]["PortNumber"], 0x901F)
        self.assertEqual(d.requests[0]["DeviceID"], 7)

    def test_connect_refused(self):
        d = self.run_daemon([reply({"MessageType": "Result", "Number": 3})])
        with self.assertRaisesRegex(usbmux.UsbmuxError, "connection refused"):
            usbmux.Usbmux(d.path).connect(7, 8000)

    def test_tag_mismatch(self):
        d = self.run_daemon([reply({"DeviceList": []}, tag=99)])
        with self.assertRaisesRegex(usbmux.UsbmuxError, "tag"):
            usbmux.Usbmux(d.path).list_devices()

    def test_oversized_reply_rejected(self):
        d = self.run_daemon([usbmux.HEADER.pack(usbmux.MAX_REPLY + 1, 1, 8, 1)])
        with self.assertRaisesRegex(usbmux.UsbmuxError, "out of bounds"):
            usbmux.Usbmux(d.path).list_devices()

    def test_malformed_plist_rejected(self):
        junk = b"not a plist"
        d = self.run_daemon([lambda t: usbmux.HEADER.pack(16 + len(junk), 1, 8, t) + junk])
        with self.assertRaisesRegex(usbmux.UsbmuxError, "malformed"):
            usbmux.Usbmux(d.path).list_devices()

    def test_truncated_reply(self):
        d = self.run_daemon([lambda t: usbmux.HEADER.pack(100, 1, 8, t) + b"<?xml"])
        with self.assertRaisesRegex(usbmux.UsbmuxError, "closed"):
            usbmux.Usbmux(d.path).list_devices()

    def test_listen_events(self):
        d = self.run_daemon([reply({"MessageType": "Result", "Number": 0}), reply(DEVICE, tag=0),
                             reply({"MessageType": "Detached", "DeviceID": 7}, tag=0)])
        events = []
        for e in usbmux.Usbmux(d.path).listen():
            events.append(e)
            if len(events) == 3:
                break
        self.assertEqual(events[0], ("listening", None))
        self.assertEqual(events[1][0], "attached")
        self.assertEqual(events[2], ("detached", 7))

    def test_bad_port(self):
        with self.assertRaises(usbmux.UsbmuxError):
            usbmux.Usbmux("/nonexistent").connect(1, 0)


class ProtocolTests(unittest.TestCase):
    def test_roundtrip_split_feed(self):
        raw = protocol.pack(protocol.HELLO, 3, 9, b"abc") + protocol.pack(protocol.RELEASE_ALL, 3, 10)
        r = protocol.Reader()
        self.assertEqual(r.feed(raw[:7]), [])
        self.assertEqual(r.feed(raw[7:]), [(protocol.HELLO, 3, 9, b"abc"), (protocol.RELEASE_ALL, 3, 10, b"")])

    def test_rejects_bad_magic_version_kind_length(self):
        good = protocol.pack(protocol.HELLO, 0, 1, b"x")
        for bad, msg in [(b"XX" + good[2:], "magic"), (good[:2] + b"\x02" + good[3:], "version"),
                         (good[:3] + b"\x63" + good[4:], "kind")]:
            with self.assertRaisesRegex(protocol.ProtocolError, msg):
                protocol.Reader().feed(bad)
        huge = protocol.HEADER.pack(b"ZR", 1, protocol.HELLO, 0, 1, protocol.CONTROL_MAX + 1)
        with self.assertRaisesRegex(protocol.ProtocolError, "exceeds"):
            protocol.Reader().feed(huge)
        with self.assertRaises(protocol.ProtocolError):
            protocol.pack(protocol.HELLO, 0, 1, b"x" * (protocol.CONTROL_MAX + 1))

    def test_hello_negotiation(self):
        ok = protocol.parse_hello(protocol.hello("phone", required={"probe.hello"}, optional={"future.x"}))
        self.assertEqual(ok, {"role": "phone", "capabilities": ["probe.hello"]})
        with self.assertRaisesRegex(protocol.ProtocolError, "unsupported capabilities"):
            protocol.parse_hello(protocol.hello("phone", required={"input.touch"}))
        for bad in [b"\xff", b"[]", b'{"proto":2,"role":"phone"}', b'{"proto":1,"role":"x"}',
                    b'{"proto":1,"role":"phone","optional":"a"}',
                    ('{"proto":1,"role":"phone","optional":%s}' % (["c"] * 33)).replace("'", '"').encode()]:
            with self.assertRaises(protocol.ProtocolError):
                protocol.parse_hello(bad)


if __name__ == "__main__":
    unittest.main()


class PhoneProbeHostTests(unittest.TestCase):
    """Builds othertweaks/remote/phone/probe.c for this Mac and talks to it over loopback TCP.
    This checks the probe's protocol handling on macOS; it is not evidence from an iPhone."""

    @classmethod
    def setUpClass(cls):
        import shutil, subprocess
        if not shutil.which("clang"):
            raise unittest.SkipTest("clang not available")
        cls.tmp = tempfile.TemporaryDirectory()
        src = Path(__file__).resolve().parents[2] / "phone" / "probe.c"
        cls.exe = os.path.join(cls.tmp.name, "probe")
        subprocess.run(["clang", "-Wall", "-Wextra", "-Werror", "-O2", "-o", cls.exe, str(src)], check=True)
        s = socket.socket(); s.bind(("127.0.0.1", 0)); cls.port = s.getsockname()[1]; s.close()
        cls.proc = subprocess.Popen([cls.exe, str(cls.port)], stderr=subprocess.PIPE)
        import time
        for _ in range(50):
            try:
                socket.create_connection(("127.0.0.1", cls.port), timeout=0.2).close()
                break
            except OSError:
                time.sleep(0.05)

    @classmethod
    def tearDownClass(cls):
        cls.proc.terminate(); cls.proc.wait(); cls.proc.stderr.close(); cls.tmp.cleanup()

    def exchange(self, raw):
        with socket.create_connection(("127.0.0.1", self.port), timeout=2) as s:
            s.sendall(raw)
            r = protocol.Reader()
            while True:
                data = s.recv(4096)
                if not data:
                    return []
                frames = r.feed(data)
                if frames:
                    return frames

    def test_hello_ack(self):
        kind, epoch, seq, payload = self.exchange(
            protocol.pack(protocol.HELLO, 5, 1, protocol.hello("mac", optional=protocol.SUPPORTED)))[0]
        self.assertEqual((kind, epoch, seq), (protocol.HELLO_ACK, 5, 1))
        self.assertEqual(protocol.parse_hello(payload), {"role": "phone", "capabilities": ["probe.hello"]})

    def test_rejects_wrong_version_and_oversize(self):
        bad = protocol.HEADER.pack(b"ZR", 2, protocol.HELLO, 0, 1, 0)
        self.assertEqual(self.exchange(bad)[0][0], protocol.ERROR)
        huge = protocol.HEADER.pack(b"ZR", 1, protocol.HELLO, 0, 1, protocol.CONTROL_MAX + 1)
        self.assertEqual(self.exchange(huge)[0][0], protocol.ERROR)

    def test_bad_magic_closes(self):
        self.assertEqual(self.exchange(b"XX" + bytes(14)), [])
