# <img src="https://cdn.simpleicons.org/claude/D97757" width="28"> Claude on iOS 16

**Status: 🧪 in testing**

| | |
|---|---|
| App version | 1.261123.51 |
| Tested on | iOS 16.1 simulator, iPhone 12 Pro Max (iOS 16.1.2) |
| Opens in simulator | ✅ |
| Opens on device | ❌ crash at launch, being investigated |

## What ZIRCON adds for Claude
- 🧩 SwiftUI, Observation and AuthenticationServices APIs from iOS 17/18
- 🔗 Working `URL.host(percentEncoded:)` and friends (they crash on iOS 16.0–16.1)
- ♿️ iOS 17 accessibility notifications
- 🩺 HealthKit, PencilKit and UIKit additions the app links against

## Known issues
- Crashes at launch on a real device; simulator is fine. Fix in progress.
