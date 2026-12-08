# Zircon Remote: USB probe and phone adapter design

Status: probe stage, packaged as **Zircon RC** 0.0.1 (`com.ra5i.zircon-rc`, `Section: Other Tweaks`). The Mac-side probe runs against the macOS usbmuxd. The phone-side probe builds for iOS, and it has been tested only on macOS over loopback. Nothing here has run on an iPhone.

Labels: **observed** (run on this Mac or the phone, with output kept), **declared** (export present in Zircon's iOS 16.1.2 symbol database, which is built from SDK `.tbd` stubs and the iOS 16.1 simulator runtime, not from the phone), **proposed** (design, not built), **unresolved**.

## Mac probe: `othertweaks/remote/mac`

```bash
cd othertweaks/remote/mac
/usr/bin/python3 -m zremote devices
/usr/bin/python3 -m zremote watch --seconds 10
/usr/bin/python3 -m zremote hello <device-id> <port>
/usr/bin/python3 -m unittest discover -s tests
```

- Talks to the system daemon at `/var/run/usbmuxd`. It never starts, replaces or proxies a usbmux daemon.
- usbmux framing: a 16-byte little-endian header (total length, version 1, message type 8 = plist, tag), then an XML plist. Requests: `ListDevices`, `Listen`, `Connect`. `Connect` sends `PortNumber` in network byte order. Reply size, device count and tags are checked, and malformed plists are rejected.
- `devices` prints the device ID, connection type, product ID and speed. It never prints serial numbers.
- **Diagnostic only.** The probe is unauthenticated, carries no input messages and can't control anything. Pairing and authenticated encryption come before any input message type exists.

Observed on this Mac (macOS 26.5.1, `/usr/bin/python3` 3.9.6), 2026-12-08:

- `devices` → `{"devices": []}`, exit 0. The daemon answered, and no phone was attached.
- `watch --seconds 3` → `{"event": "listening"}` after 0.127 s. The daemon acknowledged `Listen` with Result 0, and no attach events followed in 3 s.
- `hello 1 8100` → `usbmuxd result 2 (bad device)`, exit 1. This is the daemon's real reply for a device that isn't attached.

The unit tests use a local fake daemon. They test parsing and bounds, and they aren't evidence that a device works.

## Zircon Remote wire protocol 1 (probe subset)

Each stream carries frames with a 16-byte big-endian header: magic `ZR`, version u8, kind u8, epoch u32, seq u32 and length u32, followed by the payload.

- Control and media use **separate usbmux streams**, so a media frame never queues ahead of a control or stop message. Size limits are 64 KiB for a control frame and 8 MiB for a media frame.
- Kinds in this subset: `HELLO`, `HELLO_ACK`, `ERROR` and `RELEASE_ALL`. Unknown kinds, other versions, a bad magic or an oversized length end the stream.
- A `HELLO` is UTF-8 JSON in the form `{proto, role, required[], optional[]}`, with at most 32 capability names of up to 64 bytes each. Unknown optional capabilities are ignored, and an unknown required one fails the handshake with a named error.
- The epoch increments on every reconnect. Input that carries an old epoch is discarded and never replayed.

## Phone probe: `othertweaks/remote/phone/probe.c`

`zircon-rc-probe [port]` (default 47100) listens on 127.0.0.1 only. It answers `HELLO` with `HELLO_ACK`, accepts `RELEASE_ALL` (there's nothing to release, because it holds no input), and answers anything else with `ERROR` and closes. A peer that stays silent is dropped after 30 s. It never starts at boot, so run it by hand. It captures nothing and injects nothing.

Tested on this Mac: three host tests build `probe.c` with clang and exchange frames over loopback TCP (hello/ack, wrong version, oversized frame, bad magic). On an iPhone13,4 (2026-12-08), Zircon RC 0.0.1 installed from the APT repo answered `zremote hello 3 47100` over USB (480 Mbit/s): HELLO_ACK as `phone`, 1.13 ms to connect, 0.55 ms hello round trip, one sample. So usbmuxd does reach a socket bound to the phone's 127.0.0.1. The iOS build and the Wi-Fi state weren't recorded.

## Packages

```bash
zsh othertweaks/build-packages.sh rc all       # rootless, rootful, roothide → othertweaks/build/debs/
```

Each deb contains only `usr/bin/zircon-rc-probe` (arm64, minimum iOS 15.0, ldid ad-hoc signed), under `/var/jb` for rootless. None of them has been installed on a device.

## Phone side: proposed adapters

The phone service is a separate root daemon installed through the bootstrap's own launchd path. It's controlled by a small app, and nothing is injected into SpringBoard unless a measured need for that appears.

### Evidence from the phone (iOS 16.1.2, 20B110)

- **The phone's dyld shared cache** was read over USB: 46 files, 3,352,625,152 bytes, kept in the private workspace only. `ipsw` 3.1.752 found `_CARenderServerRenderDisplay` (QuartzCore), `_IOMobileFramebufferGetMainDisplay` and `_IOMobileFramebufferGetLayerDefaultSurface` (IOMobileFramebuffer), `_BKSHIDEventSetDigitizerInfo` (BackBoardServices) and `_IOHIDEventCreateDigitizerFingerEvent` (IOKit). These are **observed** exports.
- **Signature of `CARenderServerRenderDisplay`, from disassembly (observed):** `bool (mach_port_t server, CFStringRef display, IOSurfaceRef surface, int32_t x, int32_t y)`. If `server` is 0, it calls `CARenderServerGetServerPort`. `display` must be non-null and is read with `CFStringGetCString` as UTF-8. `surface` is checked with `CFGetTypeID` against `IOSurfaceGetTypeID`. `x` and `y` are stored as two 32-bit words in the MIG request. The wrapper returns `inner != 0`.
- **Execution limit (observed):** as `mobile`, an ad-hoc binary copied to the phone is killed on launch (exit 137), even from inside jbroot. `jbctl trustcache add` needs root. Installed through dpkg, as in the Zircon RC package, a binary runs.
- **Roothide runs ad-hoc binaries only from inside its own tree** (observed): `/usr/local/bin` works, while `/tmp` and `$(jbroot /var/root)` are killed with exit 137. New builds also need `jbctl trustcache add $(jbroot <path>)` as root.
- **Whole-display capture works** (observed 2026-12-08, `captest`, run as root through USB SSH):
  - Without an entitlement, `CARenderServerRenderDisplay(0, "LCD", surface, 0, 0)` returns true but the frame is all black, even with a 300 ms wait.
  - Signed with only `com.apple.QuartzCore.global-capture` (`phone/captest.entitlements`), 1284×2778 BGRA frames come out with stride 5248 and 14,094/14,094 sampled pixels non-black. Over 60 calls, a render takes 4.70 ms on average (first 6.57 ms, max 7.03 ms). A single cold call took 10.7 ms.
  - The display names `Main`, `main`, `TVOut` and `display0` return false. `LCD` returns true.
  - One saved frame showed the live screen: status bar, NewTerm and the keyboard. It's kept private.
- `com.apple.QuartzCore.secure-capture` is never requested, so protected content stays protected.
- **Not measured yet:** how many *distinct* frames per second the compositor provides. Render-call time isn't capture cadence. Also not tested yet: rotation, the lock screen, app switching, and the CPU and thermal cost.

### Capture adapter

| Candidate | Evidence | Status |
|---|---|---|
| `CARenderServerRenderDisplay`, `CARenderServerGetPort` (QuartzCore) | declared | Signature and required entitlements unverified, so they must be established by disassembling the phone's own dyld shared cache before any call is written |
| `IOMobileFramebuffer*` (main display, layer surface) | not in the database, because the database has no stubs for it. This does **not** mean it's absent on the device | unresolved: check the phone's dyld cache exports |
| `IOSurfaceCreate`, `IOSurfaceLock`, `IOSurfaceGetBaseAddress` (IOSurface) | declared | public API, used for the shared capture buffer |
| `CVPixelBufferCreateWithIOSurface` (CoreVideo) | declared | wraps the IOSurface for the encoder without a copy |
| ReplayKit (`RPScreenRecorder`) | public API | app-only capture. It isn't whole-device capture, so it isn't the main path |

The adapter returns a capability error on any OS build that hasn't been tested. It reports pixel format, stride, orientation and the measured distinct-frame cadence.

### Encoder

`VTCompressionSessionCreate`, `VTSessionSetProperty` and `kVTVideoEncoderSpecification_EnableLowLatencyRateControl` are declared. The encoder uses hardware H.264 first, checks the result of every property it sets, and reports the result of each property that is refused.

### Input adapter

| Candidate | Evidence | Status |
|---|---|---|
| `IOHIDEventCreateDigitizerEvent`, `IOHIDEventCreateDigitizerFingerEvent`, `IOHIDEventAppendEvent`, `IOHIDEventSetIntegerValue`, `IOHIDEventSetSenderID`, `IOHIDEventCreateKeyboardEvent` (IOKit) | declared | Signatures unverified. Whether backboardd accepts events from this process, and with which sender ID and entitlements, is unresolved |
| `IOHIDEventSystemClientCreate`, `IOHIDEventSystemClientCreateWithType`, `IOHIDEventSystemClientDispatchEvent` (IOKit) | declared | same |
| `BKSHIDEvent*` (BackBoardServices) | not in the database (the framework is listed without symbol data) | unresolved |

Every contact has a stable ID and the phases down, move, up and cancel. `RELEASE_ALL` is sent and acted on when a connection drops, the session ends, the epoch changes or a timeout passes. Text insertion is kept separate from key events.

## Steps on the phone (not yet done)

1. Connect the iPhone by USB, unlock it and trust this Mac. Then run `python3 -m zremote devices`: it should list one `USB` device.
2. On the phone, as root, export the symbols listed above from the running dyld shared cache, using a tool from the bootstrap (for example `dyld_shared_cache_util` or `ipsw`, if installed). Keep the output in the private workspace and record the OS build next to it.
3. Install the Zircon RC deb for the phone's scheme. Run `zircon-rc-probe` on the phone, then `python3 -m zremote hello <device-id> 47100` on the Mac. Record the result and `hello_rtt_ms`, once with Wi-Fi on and once with it off.
