# Zircon Libraries changes

Newest first. The first section is shown in Sileo and Zebra.

## 0.0.5

- Gemini: a fix for the crash after sign-in, on Skip or any choice at the "what will you use Gemini for" step. Gemini asks the Swift runtime for AsyncSequence.Failure, which iOS 18 added and iOS 16 does not have; iOS 16 then read past the end of a witness table. The profile now marks Gemini's 97 Failure witnesses, and ZirconSwiftRuntimeCompat answers those lookups the way iOS 18 does. Tested in the iOS 16.1 simulator only: the type that crashed now loads inside the running app. Not yet tested on a phone; please report how it goes.
- Claude: rebuilt with the same Failure fix (17 witnesses). Without it, the new next(isolation:) would have stopped Claude when one of those iterators threw an error. Tested in the iOS 16.1 simulator only: it opens and keeps running, and Try again with no network shows the error screen again without a crash.
- Universal engine: apps using AsyncSequence.Failure get the same fix automatically. A Failure type Zircon cannot work out stops the app with a message naming the type; nothing is guessed.
- DeepSeek 2.10.1 (patched automatically) is patched differently from 0.0.4: its Alamofire framework gets 2 Failure witnesses marked, and its next(isolation:) calls now reach real code. Not yet retested: if DeepSeek worked for you on 0.0.4, please patch it again and report whether it still does.
- Swift: AsyncIteratorProtocol.next(isolation:) now works for iterators that do not implement it themselves, typed errors included (before, it stopped with "not available on this iOS version").
- Universal engine: an app that needs a system symbol iOS 16 lacks and no Zircon framework provides is now refused with the symbol's name, instead of patched to crash where it uses it. `zircon patch --allow-missing` keeps the old behaviour and warns.
- Microsoft Copilot (consumer and Microsoft 365) is no longer a Zircon target.
- New: library/AUDIT.md lists each framework's version, build hash, tests and limitations, and counts only real code as coverage.

## 0.0.4

- Gemini: fixed the crash after sign-in (a stack overflow in Zircon's SwiftUI hover-effect stand-in, which applied itself forever). A build check now stops any stand-in that wraps itself.
- Gemini: the profile now also rewrites the type names that key paths and witness tables point to (16 in the app, 64 in two extensions); before, the screens using them would have crashed.
- Universal engine: a build with no profile is now patched by reading the app itself. Every import, and every system symbol a framework passes through, is checked against what iOS 16.1.2 exports (and the running iPhone): it is pointed at iOS's own library or a Zircon framework when one has it, or else made weak. Swift type names iOS 16 cannot read are rewritten, and every reference to them is found by Swift's record layout. The engine refuses its own result if any other byte changed.
- iOS 16.1.2 symbol database: 1,925 libraries, 374,212 symbols (about 2.8 MB).
- The patcher warns when an app has Swift parameter-pack types (`each T`), which need iOS 17: the app may crash where it uses one.
- Swift runtime: swift_coroFrameAlloc (Swift 6.2 accessors), as iOS 16's runtime would do it.
- Tested in the iOS 16.1 simulator: Gemini (profile) and DeepSeek (universal) open and keep running. Netflix uses parameter-pack types at launch and Copilot needs iOS 17 App Intents types, so both still stop.

## 0.0.3

- Gemini: fixed the crash right after launch or sign-in that 0.0.2 still had. The 0.0.2 fix also changed bytes that only looked like references to the rewritten type names (79 other type names and 9 exception-table entries), so the app read a damaged name.
- The type-name rewrite now finds references by Swift record layout only, and refuses its output if any other byte changed.
- A test covers both cases, so this cannot come back silently.

## 0.0.2

- Gemini: first fix for the sign-in crash (completed in 0.0.3).
- UIKit: trait subscripts for Bool, CGFloat and RawRepresentable traits, trait overrides on window scenes, and contains/remove on trait overrides.
- SwiftUI: real spring math (value, velocity, settling time), ScrollPosition, list section spacing, form/page/fitted presentation sizing, the highlight hover effect, scroll-view coordinate spaces and representable animations, instead of stops.
- Swift: RangeSet union, subtraction and subset checks; AsyncThrowingStream.makeStream now matches the throwing form apps use.
- 934 Swift API symbols now run real code; the rest stay as safe stops.
- New coverage database (library/coverage) listing, for 13 popular apps, every symbol iOS 16.1 still lacks, so new app support can be planned.
