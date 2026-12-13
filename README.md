<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/mark-animated-dark.svg">
    <img src="assets/brand/mark-animated.svg" width="96" height="96" alt="Zircon">
  </picture>
</p>

<h1 align="center">Zircon</h1>

<p align="center">Patch newer apps to work on older iOS versions</p>

<p align="center">
  <a href="https://ra5i.github.io/Zircon/sileo.html"><img src="assets/badges/add-sileo.png" height="48" alt="Add to Sileo"></a>
  &nbsp;
  <a href="https://ra5i.github.io/Zircon/zebra.html"><img src="assets/badges/add-zebra.png" height="48" alt="Add to Zebra"></a>
</p>

<p align="center"><a href="https://ra5i.github.io/Zircon/">ra5i.github.io/Zircon</a> · <a href="https://github.com/ra5i/Zircon/releases">Releases</a></p>

<p align="center">
  <a href="https://ra5i.github.io/Zircon/"><img src="assets/media/break.gif" width="720" alt="The Zircon mark, cut like a stone, breaking into small pieces and coming back together"></a>
</p>

<br>

<p align="center">
  <img src="assets/media/patching.gif" width="300" alt="Zircon patching a sample app that needs iOS 17">
</p>

## In the source

| | |
| --- | --- |
| **Zircon** | Run newer apps on older iOS |
| **Zircon Libraries** | What patched apps need |
| [**Zircon RC**](https://github.com/ra5i/Zircon/releases/tag/zircon-rc-v0.1.1) | Control your iPhone from a computer |
| [**Zircon MCP**](https://github.com/ra5i/Zircon/releases/tag/zircon-ai-v0.0.1) | Let your Mac inspect your iPhone |
| [**Rapid Shots**](https://github.com/ra5i/Zircon/releases/tag/rapid-shots-v1.0) | Screenshots with no wait |

## Patch an app

You need a jailbroken iPhone on iOS 16 (rootless, rootful or roothide), [TrollStore](https://github.com/opa334/TrollStore) or TrollStore Lite, and a decrypted IPA of an app you own.

1. Add `https://ra5i.github.io/Zircon/` in Sileo or Zebra and install **Zircon**
2. Open it, tap **Select IPA** and choose your file, or open an IPA from AirDrop or Files with Zircon
3. To change the copy's bundle ID or icon, open **Bundle ID and icon**
4. Tap **Patch IPA**, then **Install with TrollStore**

Copies are saved in `/var/mobile/Documents/Zircon`. Your original file is not changed. New app support arrives as **Zircon Libraries** updates.

<details>
<summary><b>How patching works, command line and building</b></summary>

<br>

Newer app builds reference system symbols that iOS 16 lacks. Zircon adds small compatibility frameworks that provide those symbols, redirects the app's imports to them, and re-signs the executable with ldid. Known builds use exact per-build profiles in `profiles/`.

Any other decrypted build is patched by the universal engine, which ships in Zircon Libraries. For every binary in the app (the executable, its frameworks and extensions) it:

- checks every import, and every symbol a framework passes through from the system, against a database of what iOS 16.1.2 exports (on the iPhone, also against the running system). A symbol that iOS has elsewhere, or a Zircon framework provides, is pointed there. If the app itself needs a symbol nothing provides, Zircon refuses it and names the symbol (`--allow-missing` makes such imports weak instead: the app loads, and that code path crashes);
- rewrites Swift type names that hold an Objective-C protocol reference the iOS 16 runtime cannot resolve, and redirects every reference to them, found by Swift record layout (metadata records, demangling caches, key path patterns, witness tables);
- marks the `Failure` witnesses of async sequences (a Swift 6 associated type iOS 16's runtime lacks) so ZirconSwiftRuntimeCompat can answer for them;
- refuses its own result if any byte changed outside the edits it intended.

Some newer Swift features have no iOS 16 equivalent, and Zircon says so instead of guessing: generic types with parameter packs (`each T`) need the iOS 17 Swift runtime, so the patcher warns that the app may crash where it uses one. An extension that needs a symbol nothing provides is left out of the copy, and an IPA that is already a Zircon copy is refused: start from the original.

### Command line

The package also installs `zircon`, which runs on macOS with Python 3.9+ and ldid.

```bash
zircon inspect App.ipa
zircon patch App.ipa
zircon patch App.ipa --bundle-id com.example.app   # install beside the original
```

### Build from source

```bash
git clone https://github.com/ra5i/Zircon.git && cd Zircon
zsh tools/release.sh
```

</details>

## Report a problem

Open an [issue](https://github.com/ra5i/Zircon/issues/new) with the log from **Settings → Debug logs**, your device, iOS version and jailbreak. Do not attach IPAs.

## Notice

Zircon is independent and not affiliated with Apple, Meta, Anthropic or any app vendor. It doesn't bypass DRM, sign-in or other security checks, and no patched apps are distributed here. See [NOTICE](NOTICE).
