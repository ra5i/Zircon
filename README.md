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
| <img src="https://cdn.simpleicons.org/instagram/E4405F" width="22"> | **Instagram** 412 · 457 | ✅ Profiles ready | [details](docs/apps/instagram-ios16.md) |
| <img src="https://cdn.simpleicons.org/claude/D97757" width="22"> | **Claude** 1.261123 | 🧪 In testing | [details](docs/apps/claude-ios16.md) |

> [!NOTE]
> ZIRCON ships **tools and compatibility libraries only**. It never includes app files (IPAs). You bring your own decrypted copy of an app you're entitled to use.

## 🧭 How it works

<p align="center"><img src="assets/how-it-works.svg" alt="Your IPA → Analyse → Patch → Install" width="100%"></p>

1. **Analyse** — ZIRCON reads the app and lists every API, class and symbol it needs that iOS 16 doesn't have.
2. **Patch** — those imports are pointed at small ZIRCON frameworks that provide them (or fix ones that are broken on 16.x).
3. **Install** — the app is repackaged and installed with TrollStore. Nothing on the system is modified.

## 📁 Inside

```text
core/zircon/        🧠 analysis & patching tools (Python)
library/adapters/   💎 compatibility frameworks (Swift / ObjC)
profiles/           📋 per-app, per-version patch profiles
tools/              🛠  app assembly & simulator harness
tests/              ✅ unit tests
```

## 🚀 Quick start

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
PYTHONPATH=core python3 -m zircon.compat_plan --help
```

Build a compatibility framework (needs Xcode):

```bash
zsh library/adapters/swiftapi/build.sh
```

## 📱 Requirements

- iPhone on **iOS 16.x** with **TrollStore**
- A Mac with **Xcode** to build the frameworks
- Your own decrypted IPA of the app

## 🤝 Contributing

Found an app that crashes on iOS 16? Open an issue with the app version, your iOS version and the crash log (remove anything personal first).

## ⚖️ Legal

ZIRCON is independent and not affiliated with Apple, Meta, Anthropic or any app vendor. It doesn't bypass DRM, sign-in, or any security check. See [NOTICE](NOTICE).

<p align="center"><img src="assets/logo.svg" width="48" alt=""><br><sub>made with 💎 for older iPhones</sub></p>
