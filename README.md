<p align="center">
  <img src="assets/banner.svg" alt="ZIRCON — newer iOS apps on the iPhone you already have" width="100%">
</p>

<p align="center">
  <img alt="iOS 16" src="https://img.shields.io/badge/iOS-16.1-tested-5b8cff?style=for-the-badge&logo=apple&logoColor=white">
  <img alt="TrollStore" src="https://img.shields.io/badge/TrollStore-ready-c06bff?style=for-the-badge">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-compat-F05138?style=for-the-badge&logo=swift&logoColor=white">
  <img alt="Python" src="https://img.shields.io/badge/Python-3.11+-3776AB?style=for-the-badge&logo=python&logoColor=white">
</p>

<p align="center"><b>Apps dropped iOS 16. Your iPhone didn't have to.</b><br>
ZIRCON fills in the iOS 17/18 pieces modern apps expect, so they open and run on iOS 16.</p>

---

## ✨ Apps

| | App | Status | Notes |
|:-:|---|---|---|
| <img src="https://cdn.simpleicons.org/instagram/E4405F" width="22"> | **Instagram** 457.0.0 | ✅ Profiles ready | [details](docs/apps/instagram-ios16.md) |
| <img src="https://cdn.simpleicons.org/claude/D97757" width="22"> | **Claude** 1.261123.51 | 🧪 In testing | [details](docs/apps/claude-ios16.md) |

> [!NOTE]
> ZIRCON ships **tools and compatibility libraries only**. It never includes app files (IPAs). You bring your own decrypted copy of an app you're entitled to use.

## 🧭 How it works

<p align="center"><img src="assets/how-it-works.svg" alt="Your IPA → Analyse → Patch → Install" width="100%"></p>

1. **Analyse** — ZIRCON reads the app and lists every API, class and symbol it needs that iOS 16 doesn't have.
2. **Patch** — those imports are pointed at small ZIRCON frameworks that provide them (or fix ones that are broken on 16.x).
3. **Install** — the app is repackaged and installed with TrollStore. Nothing on the system is modified.

## 📁 Inside

```text
patcher/zircon      ⚡️ one-command patcher (pure Python, runs on iPhone)
core/zircon/        🧠 analysis & patching tools (Python)
library/adapters/   💎 compatibility frameworks (Swift / ObjC)
profiles/           📋 per-app, per-version patch profiles
tools/              🛠  app assembly & simulator harness
tests/              ✅ unit tests
```

## 🚀 Install

### 📲 On your iPhone (Sileo / Zebra)

1. Add the repo **`https://ra5i.github.io/Zircon/`**
   &nbsp;[<kbd>➕ Add to Sileo</kbd>](https://ra5i.github.io/Zircon/) &nbsp;[<kbd>➕ Add to Zebra</kbd>](https://ra5i.github.io/Zircon/)
2. Install **ZIRCON** (it pulls in `python3` and `ldid` automatically).
3. Put your decrypted IPA in Files, open **NewTerm** and run:

```bash
zircon list
zircon patch /var/mobile/Documents/Instagram.ipa
```

4. Open the new `Instagram_ZIRCON.ipa` with **TrollStore**. Done ✨

### 💻 On a Mac or Linux

Download `zircon-<version>.zip` from [Releases](https://github.com/ra5i/Zircon/releases), unzip, then:

```bash
brew install ldid        # Linux: install ldid from your package manager
./zircon patch Instagram.ipa
```

> [!IMPORTANT]
> ZIRCON only patches the **exact app version** listed in `zircon list`, and only an IPA you decrypted yourself. Encrypted App Store IPAs are refused.

## 🛠 For developers

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python3 -m core.zircon.compat_plan --help                    # analysis & patch planning
zsh library/adapters/swiftapi/build.sh                       # build a framework (Xcode)
python3 tools/make_patch_profile.py ORIG.app PATCHED.app meta.json out.patch.json
zsh tools/build-deb.sh && zsh tools/build-apt-repo.sh <dir> dist/*.deb
```

## 🤝 Contributing

Found an app that crashes on iOS 16? Open an issue with the app version, your iOS version and the crash log (remove anything personal first).

## ⚖️ Legal

ZIRCON is independent and not affiliated with Apple, Meta, Anthropic or any app vendor. It doesn't bypass DRM, sign-in, or any security check. See [NOTICE](NOTICE).

<p align="center"><img src="assets/logo.svg" width="48" alt=""><br><sub>made with 💎 for older iPhones</sub></p>
