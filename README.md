<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/mark-animated-dark.svg">
    <img src="assets/brand/mark-animated.svg" width="88" height="88" alt="Zircon">
  </picture>
</p>

<h1 align="center">Zircon</h1>

<p align="center">Patch unsupported apps for your older iOS device.</p>

<p align="center">
  <a href="https://github.com/ra5i/Zircon/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/ra5i/Zircon?style=flat-square&color=111214&label=release"></a>
  <a href="https://ra5i.github.io/Zircon/"><img alt="APT source" src="https://img.shields.io/badge/source-ra5i.github.io%2FZircon-111214?style=flat-square"></a>
</p>

<p align="center">
  <img src="assets/screens/home.png" width="220" alt="Patcher">
  &nbsp;
  <img src="assets/screens/components.png" width="220" alt="Components">
  &nbsp;
  <img src="assets/screens/patching.png" width="220" alt="Patching">
</p>

## Requirements

- A jailbroken iPhone on iOS 16: rootless, rootful or roothide
- [TrollStore](https://github.com/opa334/TrollStore) or TrollStore Lite (required)
- A decrypted IPA of an app you own

## Install

<p>
  <a href="https://ra5i.github.io/Zircon/sileo.html"><img src="assets/badges/add-sileo.png" height="52" alt="Add to Sileo"></a>
  &nbsp;
  <a href="https://ra5i.github.io/Zircon/zebra.html"><img src="assets/badges/add-zebra.png" height="52" alt="Add to Zebra"></a>
</p>

Or add the source in Sileo or Zebra:

```text
https://ra5i.github.io/Zircon/
```

Rootless, rootful and roothide packages are provided and tested.

Zircon comes in two packages. **Zircon** is the app and the `zircon` command. **Zircon Libraries** (`com.ra5i.zircon-libraries`) holds the compatibility frameworks and app profiles; Zircon depends on it, so your package manager installs both. New API coverage and app profiles arrive as Zircon Libraries updates, and Zircon itself only updates for new features and design changes.

## Use

1. Open Zircon, tap **Select IPA** and choose a decrypted IPA.
2. Review the components, then tap **Patch IPA**.
3. Tap **Install with TrollStore**.

Patched copies are saved in `/var/mobile/Documents/Zircon` and listed under **Copies**. The original IPA is not modified.

## How it works

Newer app builds reference system symbols that iOS 16 lacks. Zircon adds small compatibility frameworks that provide those symbols, redirects the app's imports to them, and re-signs the executable with ldid. Known builds use exact per-build profiles in `profiles/`.

## Command line

The package also installs `zircon`, which runs on macOS with Python 3.9+ and ldid.

```bash
zircon inspect App.ipa
zircon patch App.ipa
```

## Build from source

```bash
git clone https://github.com/ra5i/Zircon.git && cd Zircon
zsh tools/release.sh
```

## Report a problem

Open an [issue](https://github.com/ra5i/Zircon/issues/new) with the log from **Settings → Debug logs**, your device, iOS version and jailbreak. Do not attach IPAs.

## Notice

Zircon is independent and not affiliated with Apple, Meta, Anthropic or any app vendor. It doesn't bypass DRM, sign-in or other security checks, and no patched apps are distributed here. See [NOTICE](NOTICE).
