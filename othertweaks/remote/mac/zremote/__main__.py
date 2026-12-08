"""zremote USB probe (diagnostic only: unauthenticated, no input injection).

    python3 -m zremote devices            list devices usbmuxd reports (no serials printed)
    python3 -m zremote watch [--seconds N] print attach/detach events
    python3 -m zremote hello ID PORT      open a usbmux stream to PORT on device ID and exchange hellos
    python3 -m zremote setup|doctor|ssh   Zircon RC Helper (see helper.py)
"""
import argparse
import json
import socket
import sys
import time

from . import helper, protocol, usbmux


def cmd_devices(a, mux):
    print(json.dumps({"socket": mux.path, "devices": mux.list_devices()}))
    return 0


def cmd_watch(a, mux):
    mux.timeout = a.seconds
    end = time.monotonic() + a.seconds
    try:
        for kind, value in mux.listen():
            print(json.dumps({"t": round(time.monotonic(), 3), "event": kind, "value": value}), flush=True)
            if time.monotonic() >= end:
                break
    except socket.timeout:
        pass
    return 0


def cmd_hello(a, mux):
    t0 = time.monotonic()
    s = mux.connect(a.device, a.port)
    with s:
        t1 = time.monotonic()
        s.sendall(protocol.pack(protocol.HELLO, 0, 1, protocol.hello("mac", optional=protocol.SUPPORTED)))
        reader = protocol.Reader()
        while True:
            data = s.recv(4096)
            if not data:
                raise protocol.ProtocolError("peer closed before HELLO_ACK")
            frames = reader.feed(data)
            if frames:
                break
        kind, epoch, seq, payload = frames[0]
        if kind != protocol.HELLO_ACK:
            raise protocol.ProtocolError(f"expected HELLO_ACK, got kind {kind}")
        peer = protocol.parse_hello(payload)
        t2 = time.monotonic()
    print(json.dumps({"device": a.device, "port": a.port, "peer": peer, "epoch": epoch,
                      "connect_ms": round((t1 - t0) * 1000, 2), "hello_rtt_ms": round((t2 - t1) * 1000, 2)}))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(prog="zremote")
    ap.add_argument("--socket", default=usbmux.SOCKET_PATH)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("devices")
    w = sub.add_parser("watch"); w.add_argument("--seconds", type=float, default=10.0)
    h = sub.add_parser("hello"); h.add_argument("device", type=int); h.add_argument("port", type=int)
    sub.add_parser("setup"); sub.add_parser("doctor")
    sh = sub.add_parser("ssh"); sh.add_argument("--root", action="store_true"); sh.add_argument("command", nargs="*")
    a = ap.parse_args(argv)
    mux = usbmux.Usbmux(a.socket)
    try:
        if a.cmd in ("setup", "doctor"):
            return helper.setup(mux, change=a.cmd == "setup")
        if a.cmd == "ssh":
            return helper.ssh_shell(mux, a.command, user="root" if a.root else "mobile")
        return {"devices": cmd_devices, "watch": cmd_watch, "hello": cmd_hello}[a.cmd](a, mux)
    except (usbmux.UsbmuxError, protocol.ProtocolError, OSError) as e:
        print(json.dumps({"error": type(e).__name__, "detail": str(e)}), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
