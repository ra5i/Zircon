<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/mark-animated-dark.svg">
    <img src="assets/brand/mark-animated.svg" width="88" height="88" alt="Zircon">
  </picture>
</p>

<h1 align="center">Zircon</h1>

<p align="center">Newer apps on older iOS, and a few tools for a jailbroken iPhone</p>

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

## What is in the source

| Package | What it does |
| --- | --- |
| **Zircon** | Patches a decrypted app so it opens on iOS 16 |
| **Zircon Libraries** | The newer iOS calls that patched apps need. Zircon installs it for you |
| [**Zircon RC**](https://github.com/ra5i/Zircon/releases/tag/zircon-rc-v0.1.1) | See and control your iPhone from a Mac or a Windows PC |
| [**Zircon AI**](https://github.com/ra5i/Zircon/releases/tag/zircon-ai-v0.0.1) | Lets a paired Mac read the screen and system state while you build tweaks |
| [**Rapid Shots**](https://github.com/ra5i/Zircon/releases/tag/rapid-shots-v1.0) | Every press of the screenshot buttons takes a screenshot |

Zircon RC, Zircon AI and Rapid Shots are built for roothide and tested on iOS 16.1.2. The rest of this page is about the patcher.

## Requirements

- A jailbroken iPhone on iOS 16 (rootless, rootful or roothide)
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

New app profiles arrive as Zircon Libraries updates. Zircon itself only updates for new features.

## Use

1. Open Zircon, tap **Select IPA** and choose a decrypted IPA.
2. Review the components, then tap **Patch IPA**.
3. Tap **Install with TrollStore**.

Patched copies are saved in `/var/mobile/Documents/Zircon` and listed under **Copies**. The original IPA is not modified.

## How it works

Newer app builds reference system symbols that iOS 16 lacks. Zircon adds small compatibility frameworks that provide those symbols, redirects the app's imports to them, and re-signs the executable with ldid. Known builds use exact per-build profiles in `profiles/`.

Any other decrypted build is patched by the universal engine, which ships in Zircon Libraries. For every binary in the app (the executable, its frameworks and extensions) it:

- checks every import, and every symbol a framework passes through from the system, against a database of what iOS 16.1.2 exports (on the iPhone, also against the running system). A symbol that iOS has elsewhere, or a Zircon framework provides, is pointed there. If the app itself needs a symbol nothing provides, Zircon refuses it and names the symbol (`--allow-missing` makes such imports weak instead: the app loads, and that code path crashes);
- rewrites Swift type names that hold an Objective-C protocol reference the iOS 16 runtime cannot resolve, and redirects every reference to them, found by Swift record layout (metadata records, demangling caches, key path patterns, witness tables);
- marks the `Failure` witnesses of async sequences (a Swift 6 associated type iOS 16's runtime lacks) so ZirconSwiftRuntimeCompat can answer for them;
- refuses its own result if any byte changed outside the edits it intended.

Some newer Swift features have no iOS 16 equivalent, and Zircon says so instead of guessing: generic types with parameter packs (`each T`) need the iOS 17 Swift runtime, so the patcher warns that the app may crash where it uses one. An extension that needs a symbol nothing provides is left out of the copy, and an IPA that is already a Zircon copy is refused: start from the original.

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
