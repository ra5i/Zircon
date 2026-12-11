# Zircon RC 0.1.0 for Windows

See, hear and control a jailbroken iPhone from a Windows PC, over USB or Wi-Fi.

## What you need

- Windows 10 or 11, 64-bit.
- Zircon RC 0.1.0 or newer on the iPhone, from the Zircon source `https://ra5i.github.io/Zircon/`.
- **Apple Devices** from the Microsoft Store (or iTunes). Windows uses it to talk to an iPhone over USB. Pairing needs USB once.

## Set up

1. Install Apple Devices and open it once. Plug in the iPhone, unlock it and tap **Trust**.
2. Open **Zircon RC.exe**. There is nothing to install.
3. On the USB tab, press **Pair with iPhone**. The iPhone asks you to allow it. Check that both show the same code, then tap **Allow**.

This build is not signed, so Windows may ask before it opens it the first time.

## Over Wi-Fi

1. On the iPhone, open **Zircon RC** and tap **Host**.
2. On the PC, pick the Wi-Fi tab and press **Search nearby**. You can also type the address the iPhone shows.

## Use

- Click to tap, drag to swipe, use the wheel or touchpad to scroll.
- Type on the PC keyboard. Ctrl works as the iPhone's Command key, so Ctrl+C and Ctrl+V copy and paste on the iPhone.
- **Settings:** the gear button shows how you are connected, the iPhone address, ports 47101 and 47102 and this app's version. It also has switches to turn the W A S D keys off and to reverse A and D.
- **W A S D:** A swipes right, D swipes left, W shows the app switcher and S goes Home. The app cannot see the iPhone's keyboard, so when you press any other letter or number it switches to typing and W A S D type letters until you press Esc or the keyboard button. Click the keyboard button before you start a word with W, A, S or D.
- Home is Ctrl+Shift+H, App Switcher Ctrl+Shift+A, Connection Details Ctrl+Shift+D. Right-click the top bar for the same list.
- The speaker button picks where sound plays, or mutes it.
- Alt+1, Alt+2 and Alt+3 switch between Mirror, USB and Wi-Fi.

Mirror is for the Mac only. Apple's Screen Mirroring does not send to Windows.

## Forget this PC

Delete the `Zircon RC` folder in `%LOCALAPPDATA%`. To revoke it on the iPhone, run `zircon-rcctl unpair` there.
