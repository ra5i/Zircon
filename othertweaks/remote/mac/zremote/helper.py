"""Zircon RC Helper: guided setup and checks for Zircon RC, run on the Mac.

    python3 -m zremote setup        find the iPhone, set up SSH-key access over USB, test the probe
    python3 -m zremote ssh [CMD]    open a shell (or run CMD) on the iPhone over the USB cable
    python3 -m zremote doctor       check every piece without changing anything

SSH runs through usbmuxd (the cable), never Wi-Fi. The helper never asks for or stores a password:
access uses a dedicated key (~/.ssh/zircon_phone) that the owner adds on the phone, and the owner
can revoke it by deleting that one line.
"""
import json
import os
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

from . import protocol, usbmux

KEY = Path.home() / ".ssh" / "zircon_phone"
KNOWN = Path.home() / ".ssh" / "zircon_phone_known_hosts"
SSH_PORTS = (22, 2222)
PROBE_PORT = 47100
TTY = sys.stdout.isatty()


def c(code, s):
    return f"\033[{code}m{s}\033[0m" if TTY else s


def ok(msg): print(f"  {c('38;5;114', '✔')} {msg}")
def bad(msg): print(f"  {c('38;5;203', '✖')} {msg}")
def info(msg): print(f"  {c('38;5;245', '·')} {msg}")
def head(n, msg): print(f"\n{c('1', f'{n}  {msg}')}")


def spin(msg, fn, *a):
    """Run fn(*a) in a thread with a spinner; return its result or raise its exception."""
    box = {}
    t = threading.Thread(target=lambda: box.update(r=_try(fn, *a)), daemon=True)
    t.start()
    i = 0
    while t.is_alive():
        if TTY:
            sys.stdout.write(f"\r  {c('38;5;80', '⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'[i % 10])} {msg}")
            sys.stdout.flush()
        i += 1
        t.join(0.08)
    if TTY:
        sys.stdout.write("\r\033[K")
    kind, val = box["r"]
    if kind == "err":
        raise val
    return val


def _try(fn, *a):
    try:
        return ("ok", fn(*a))
    except Exception as e:  # handed back to the caller's thread
        return ("err", e)


def find_device(mux):
    devs = [d for d in mux.list_devices() if d["connection"] == "USB"]
    return devs[0] if devs else None


class Bridge:
    """127.0.0.1:<random> on the Mac → usbmux → <port> on the iPhone. Only this Mac's loopback."""

    def __init__(self, mux, device, port):
        self.mux, self.device, self.port = mux, device, port
        self.srv = socket.socket()
        self.srv.bind(("127.0.0.1", 0))
        self.srv.listen(4)
        self.local = self.srv.getsockname()[1]
        threading.Thread(target=self._accept, daemon=True).start()

    def _accept(self):
        while True:
            try:
                a, _ = self.srv.accept()
            except OSError:
                return
            try:
                b = usbmux.Usbmux(self.mux.path).connect(self.device, self.port)
                b.settimeout(None)
            except Exception:
                a.close()
                continue
            for x, y in ((a, b), (b, a)):
                threading.Thread(target=self._pipe, args=(x, y), daemon=True).start()

    @staticmethod
    def _pipe(src, dst):
        try:
            while True:
                d = src.recv(65536)
                if not d:
                    break
                dst.sendall(d)
        except OSError:
            pass
        finally:
            for s in (src, dst):
                try:
                    s.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass

    def close(self):
        self.srv.close()


def ssh_port(mux, device):
    for p in SSH_PORTS:
        try:
            s = mux.connect(device, p)
            s.settimeout(3)
            banner = s.recv(64)
            s.close()
            if banner.startswith(b"SSH-"):
                return p, banner.decode(errors="replace").strip()
        except (usbmux.UsbmuxError, OSError):
            continue
    return None, None


def ssh_args(local, cmd=None, batch=True, user="mobile"):
    a = ["ssh", "-i", str(KEY), "-p", str(local), "-o", "IdentitiesOnly=yes",
         "-o", f"UserKnownHostsFile={KNOWN}", "-o", "HostKeyAlias=zircon-rc-phone",
         "-o", "StrictHostKeyChecking=accept-new",
         "-o", "ConnectTimeout=8"]
    if batch:
        a += ["-o", "BatchMode=yes"]
    a.append(f"{user}@127.0.0.1")
    if cmd:
        a.append(cmd)
    return a


def ssh_run(local, cmd, timeout=20):
    return subprocess.run(ssh_args(local, cmd), capture_output=True, text=True, timeout=timeout)


def hello(mux, device):
    t0 = time.monotonic()
    s = mux.connect(device, PROBE_PORT)
    with s:
        s.settimeout(5)
        s.sendall(protocol.pack(protocol.HELLO, 0, 1, protocol.hello("mac", optional=protocol.SUPPORTED)))
        r = protocol.Reader()
        frames = []
        while not frames:
            d = s.recv(4096)
            if not d:
                raise protocol.ProtocolError("probe closed the connection")
            frames = r.feed(d)
        kind, _, _, payload = frames[0]
        if kind != protocol.HELLO_ACK:
            raise protocol.ProtocolError(f"expected HELLO_ACK, got kind {kind}")
        protocol.parse_hello(payload)
    return (time.monotonic() - t0) * 1000


def phone_key_command():
    pub = KEY.with_suffix(".pub").read_text().strip()
    return ("mkdir -p ~/.ssh && chmod 700 ~/.ssh && "
            f"echo '{pub}' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys")


def ask(q):
    if not sys.stdin.isatty():
        return False
    return input(f"  {c('38;5;221', '?')} {q} [y/N] ").strip().lower() in ("y", "yes")


def setup(mux, change=True):
    print(c("1", "\nZircon RC Helper") + c("38;5;245", "  ·  USB setup for Zircon RC"))
    head("1", "iPhone on USB")
    dev = spin("asking usbmuxd for devices", find_device, mux)
    if not dev:
        bad("No iPhone on USB. Use a data cable, unlock the phone and tap Trust.")
        return 1
    ok(f"device {dev['id']} · USB · {dev['speed'] // 1_000_000 if dev['speed'] else '?'} Mbit/s")

    head("2", "SSH on the iPhone")
    port, banner = spin("looking for the jailbreak's SSH server", ssh_port, mux, dev["id"])
    if not port:
        bad("No SSH server answered on port 22 or 2222. Install OpenSSH from your package manager.")
        return 1
    ok(f"port {port} · {banner}")

    head("3", "Access key")
    if not KEY.exists():
        if not change:
            bad(f"no key at {KEY}")
            return 1
        info(f"Zircon RC uses its own SSH key, {KEY}, so no password is ever typed or stored.")
        if not ask("Create it now?"):
            bad("Skipped. Run setup again when you're ready.")
            return 1
        KEY.parent.mkdir(mode=0o700, exist_ok=True)
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "zircon-rc", "-f", str(KEY)], check=True)
        ok("key created")
    else:
        ok(f"key {KEY}")

    bridge = Bridge(mux, dev["id"], port)
    try:
        r = spin("logging in as mobile over USB", ssh_run, bridge.local, "echo zircon-ok")
        if "zircon-ok" not in r.stdout:
            bad("The iPhone does not accept the key yet.")
            print("\n    In NewTerm on the iPhone, paste this one line and press return:\n")
            print("    " + c("38;5;80", phone_key_command()) + "\n")
            info("To revoke later, delete the line ending in 'zircon-rc' from ~/.ssh/authorized_keys on the phone.")
            info("Then run: python3 -m zremote setup")
            return 2
        ok("key login works (user mobile, over USB)")

        head("4", "Phone facts")
        r = ssh_run(bridge.local, "uname -m; sw_vers -productVersion 2>/dev/null || true; "
                    "plutil /System/Library/CoreServices/SystemVersion.plist 2>/dev/null | grep -E 'ProductVersion|ProductBuildVersion'; "
                    "readlink /var/jb; dpkg-query -W -f '${Package} ${Version}\\n' com.ra5i.zircon-rc roothide ellekit 2>/dev/null")
        for line in r.stdout.strip().splitlines():
            info(line.strip())

        head("5", "Zircon RC probe")
        have = ssh_run(bridge.local, "command -v zircon-rc-probe").stdout.strip()
        if not have:
            bad("zircon-rc-probe is not installed. Install Zircon RC from the Zircon source in Sileo or Zebra.")
            return 1
        ok(have)
        ssh_run(bridge.local, f"nohup zircon-rc-probe {PROBE_PORT} >/dev/null 2>&1 & echo started")
        try:
            ms = None
            for _ in range(20):
                try:
                    ms = hello(mux, dev["id"])
                    break
                except (usbmux.UsbmuxError, OSError):
                    time.sleep(0.2)
            if ms is None:
                bad("the probe did not answer")
                return 1
            ok(f"HELLO answered by the phone in {ms:.2f} ms over USB")
        finally:
            ssh_run(bridge.local, "killall zircon-rc-probe 2>/dev/null; true")
            info("probe stopped (it never stays running)")
    finally:
        bridge.close()
    print("\n" + c("38;5;114;1", "  Ready.") + "  Zircon RC is set up for USB. Screen view and control come in a later version.\n")
    return 0


def ssh_shell(mux, cmd, user="mobile"):
    dev = find_device(mux)
    if not dev:
        print("No iPhone on USB.", file=sys.stderr)
        return 1
    port, _ = ssh_port(mux, dev["id"])
    if not port or not KEY.exists():
        print("Run `python3 -m zremote setup` first.", file=sys.stderr)
        return 1
    bridge = Bridge(mux, dev["id"], port)
    try:
        return subprocess.run(ssh_args(bridge.local, " ".join(cmd) or None, batch=bool(cmd), user=user)).returncode
    finally:
        bridge.close()
