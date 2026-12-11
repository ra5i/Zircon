# Zircon RC 0.1.1

Mirror and control a jailbroken iPhone from a Mac or a Windows PC, over USB or over Wi-Fi. This page covers the Mac; the Windows download has its own.

## What you need

- An iPhone on iOS 16 with Dopamine roothide. Only that scheme is built.
- A Mac on macOS 15 or later. The helper uses `/usr/bin/python3`.
- A USB cable for the first pairing.

## Set up

1. On the iPhone, add the Zircon source `https://ra5i.github.io/Zircon/` in Sileo or Zebra and install **Zircon RC** from Other Tweaks. The service starts on its own and a **Zircon RC** app appears on the home screen.
2. On the Mac, unzip this folder and run the helper once:

   ```sh
   ./helper/zircon-rc setup
   ```

   It finds the iPhone over USB and installs an SSH key. It asks before it creates the key and never uses a password. The app uses that key once, to pair.
3. Open **Zircon RC.app** with the iPhone plugged in. Choose **USB**. It pairs on first connect and then shows the live screen.

## Over Wi-Fi

1. Pair once over USB, as above.
2. On the iPhone, open **Zircon RC** and tap **Host**.
3. On the Mac, open **Zircon RC.app**, choose **Wireless** and press **Search nearby**. Pick the iPhone from the list.

Both devices must be on the same network. The first time, macOS asks to let Zircon RC use the local network; allow it.

Hosting is off until you turn it on, and it turns itself off after 30 minutes with nobody connected. While it is on, the iPhone listens on the local network and announces itself as `_zrc._tcp`. Only a computer you paired can connect: everything after the handshake, including the screen video and key presses, is encrypted and authenticated with a key that exists only on the iPhone and the paired Mac. Stop hosting in the app, or run `zircon-rcctl host off`.

## Mirror

**Mirror** uses the iPhone's own Screen Mirroring. It needs no jailbreak and no cable, only the same Wi-Fi.

1. On the Mac, open **Mirror** and click **Open AirPlay Settings**. Turn on **AirPlay Receiver**. You do this once.
2. On the iPhone, open Control Center, tap **Screen Mirroring** and choose your Mac. If it asks for a code, type the one on the Mac's screen.

macOS shows the picture. The speaker button picks where the Mac plays sound. Mirror only shows the iPhone. To control it, use USB or Wireless.

## Sound

**USB** and **Wireless** play the iPhone's sound on the Mac. The speaker button picks the speaker or mutes it. Turn the iPhone's own volume down if you hear both.

AirDrop on the iPhone is off during a Wireless session and comes back when it ends.

## Use

- Click to tap. Drag to swipe. A two-finger trackpad scroll scrolls the phone.
- Type on the Mac keyboard to send keys.
- **Settings:** the gear button (Mac: also Cmd+comma) shows how you are connected, the iPhone address, ports 47101 and 47102 and this app's version. It also has switches to turn the W A S D keys off and to reverse A and D.
- **W A S D:** A swipes right, D swipes left, W shows the app switcher and S goes Home. The app cannot see the iPhone's keyboard, so when you press any other letter or number it switches to typing and W A S D type letters until you press Esc or the keyboard button. Click the keyboard button before you start a word with W, A, S or D.
- Home is ⇧⌘H and the App Switcher is ⇧⌘A. Both are also in the toolbar.
- Mirror is ⌘1, USB is ⌘2 and Wireless is ⌘3. Connection details are under ⌥⌘D.
- Phone → Disconnect ends the session.

## Stop and unpair

- To stop from the iPhone over SSH, run `zircon-rcctl stop`.
- `zircon-rcctl host on|off|status` controls Wi-Fi hosting.
- To revoke one computer, run `zircon-rcctl unpair <id>`. To revoke all of them, run `zircon-rcctl unpair`. `zircon-rcctl list` shows the paired computers.
- Uninstalling the package with purge deletes every pairing.

## Privacy

Zircon RC never logs screen images, typed text or the clipboard. Screens that iOS protects, such as DRM video and secure fields, stay protected. Any app on the iPhone can ask the service to start hosting, because the Host switch is a system notification; a computer still cannot connect without its pairing key.

Wire format and key derivation are in `PROTOCOL.md`.

Also new in 0.1.1: the iPhone service can answer Zircon AI requests. Install the Zircon AI package from the same source and use the `zai` command (built from `mac-app`) to read the iPhone's screen layout and system state. It is off until you allow it in Settings on the iPhone.
