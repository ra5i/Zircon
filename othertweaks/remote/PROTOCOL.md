# Zircon RC wire protocol 2

Two TCP streams to the iPhone: control on port 47101 and media on port 47102. Over USB they go through usbmuxd to the iPhone's loopback. Over Wi-Fi they go straight to the iPhone, which listens only while Host is on and advertises `_zrc._tcp` with Bonjour.

All integers are big endian. Every frame starts with a 16-byte header: `Z`, `R`, version (2), kind, epoch u32, seq u32, length u32.

## Handshake

1. Mac sends `HELLO`: client id (32 hex characters) and a 32-byte nonce.
2. iPhone answers `HELLO_ACK`: status (0 paired, 1 not paired), a 32-byte nonce, the device name. A client that is not paired is closed after this reply, which is also how the Mac lists names while searching.
3. Mac sends `AUTH`: `HMAC(K, "zrc-auth-mac" || nc || np || id)`, where K is the 32-byte pairing key.
4. iPhone answers `AUTH_OK`: `HMAC(K, "zrc-auth-phone" || nc || np)` and the session epoch.
5. Both sides derive the session key `SK = HMAC(K, "zrc-session" || nc || np)`, the control key `HMAC(SK, "zrc-enc-ctl")` and the media key `HMAC(SK, "zrc-enc-med")`.
6. Mac opens the media stream with `MEDIA_OPEN`: epoch and `HMAC(SK, "zrc-media" || epoch)`.

## Messages after the handshake

Mac to iPhone on control: the body is encrypted with AES-256-CTR under the control key, then a 16-byte tag `HMAC(SK, header with body length || ciphertext)` is appended. The CTR block is `epoch || seq || direction || zeros`, direction 1. The iPhone drops anything with a repeated or lower seq.

iPhone to Mac on media: `FORMAT` and `VIDEO` frames carry the same construction with the media key, direction 2, and a seq counter that starts at 1 for each session.

`PONG` and `ERROR` from the iPhone are not encrypted; they carry only counters and short messages.

## Bodies

- `TOUCH`: records of phase u8, finger u8, x u16, y u16 (0 to 65535), Mac time in microseconds u32.
- `KEY`: HID page u16, usage u16, down u8.
- `FORMAT`: width u16, height u16, codec u8 (1 HEVC), parameter set count u8, then each set as length u16 and bytes.
- `VIDEO`: key frame flag u8, three zero bytes, frame number u32, timestamp u64, then the encoded frame.
- `MODE` (kind 20, Mac to iPhone): 1080-wide video u8, sound u8. Sent only when the `PONG` counters contain `rev` 3 or higher. With `rev` 4 or higher a third byte may follow: 1 asks for H.264 instead of HEVC, at most 2304 rows. It is reset to HEVC when a new session starts.
- `PAIR` (kind 9, computer to iPhone, instead of `HELLO`, unencrypted): client id 32 hex, key 32 bytes. Accepted only on loopback, which means over USB. The iPhone shows an alert with the code `HMAC-SHA256(key, "zrc-pair" || id)`, first 32 bits modulo 1000000, and stores the key only if the person taps Allow.
- `PAIRED` (kind 10): u8 0 saved, 1 refused, 2 busy, 3 failed, 4 no answer.
- `AUDIO` (kind 21, iPhone to Mac, media stream): 44.1 kHz 16-bit stereo PCM, sealed like `VIDEO`.
- `IDLE` (kind 22, iPhone to Mac, media stream): empty, keeps Wi-Fi awake. The Mac ignores it.

## Pacing

The iPhone skips capturing while more than 48 KB (Wi-Fi) or 256 KB (USB) is still unsent, so frames never queue up. The bit rate drops when it waits often and climbs back when it does not. During a Wi-Fi session the iPhone turns its AirDrop radio (`awdl0`, `llw0`) off, because it pauses Wi-Fi several times a second, and turns it back on afterwards.

## Sound

The iPhone records with the system screen-sharing audio tap, the one the built-in screen recorder uses. Sound that iOS protects stays silent.
