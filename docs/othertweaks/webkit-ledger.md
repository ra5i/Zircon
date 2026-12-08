# WebKit port: pinned revision and dependency ledger (Track A)

Status: **gate 1 (reproducible build) not passed.** The upstream baseline build fails on this host's toolchain. Each entry says whether it was observed on this Mac, documented upstream, proposed or unresolved. Nothing here has run on an iPhone.

## Pinned revision

| Item | Value | Basis |
|---|---|---|
| Tag | `releases/Apple/Safari-18-iOS-18.0` | documented upstream (`git ls-remote https://github.com/WebKit/WebKit`, 2026-12-08) |
| Commit | `5a55dc218cedb2f48c90cbf9737fa7cb61c73401` | The tag peels to this commit, and so does `WebKit-7619.1.26.30.5` |
| Version | `619.1.26.30.5` (`Configurations/Version.xcconfig`) | read from the checkout |
| Comparison baselines | `Safari-16.1-iOS-16.1.2` → `8144ce30be532790b0a436a6464dbaf76dfd6213`, `Safari-16.3-iOS-16.3` → `eeeece8c11987683f1e9a1ba5109c009ec0656c5` | documented upstream. The phone runs iOS 16.1.2 (20B110), so `Safari-16.1-iOS-16.1.2` is the stock baseline |

Uncertainty:

- Apple's release tags mark the open-source tree that Apple published for that release. The Safari 18.0 that shipped also contains Apple-internal additions (`WebKitAdditions`, internal SDK headers) that aren't in this tree. A build of this commit therefore isn't byte-identical to shipping Safari 18.0, and some features may build differently or be missing.
- Later Safari 18 tags exist up to `Safari-18.3.1-iOS-18.3.2`. 18.0 is pinned because Safari 18.0 is the project's feature reference. Picking a later 18.x for security fixes needs a separate decision.

Local reference checkout (outside the product repository): `~/zircon-refs/webkit-safari18`. It's a sparse, depth-1, blob-filtered checkout that leaves out `LayoutTests/`, `JSTests/`, `PerformanceTests/` and `Websites/`, and takes 1.4 GB.

## Upstream build workflow (documented)

- `Tools/Scripts/build-webkit --release --ios-device` drives `xcodebuild -scheme "Everything up to WebKit + Tools" -workspace WebKit.xcworkspace -destination generic/platform=iOS SDKROOT=iphoneos` (read from the build log).
- The [Building WebKit](https://webkit.org/building-webkit/) page says device builds of WebKit **cannot be installed on embedded devices.** Upstream provides no workflow for running a device build on an iPhone, so gate 2 has to be reached through Zircon's own loading path (Track B), which doesn't exist yet.
- None of the core framework configs set `IPHONEOS_DEPLOYMENT_TARGET`. The only one that does is `Tools/MiniBrowserSwiftUI`, with 14.0. Without one, the deployment target defaults to the SDK version, so the attempted build compiled for `arm64-apple-ios26.5`. The settings for an iOS 16 deployment target are **unresolved**.
- The source still has guards for older OS versions. `__IPHONE_OS_VERSION_MIN_REQUIRED` comparisons appear in 19 files under `Source/`: ≥150000 ×1, ≥160000 ×2, ≥160100 ×2, ≥170000 ×55, ≥180000 ×9, >180000 ×1. These are only starting points for the ledger. Most platform choices go through `HAVE()` and `USE()` in `Source/WTF/wtf/Platform*.h`. None of the WTF platform headers has an OS-version `#error`, but that doesn't show that iOS 16 is supported.

## Host toolchain (observed)

macOS 26.5.1 (25F80), Apple M1 Pro (arm64), 8 cores, 16 GiB RAM, 147 GiB free on the data volume. Xcode 26.6 (17F113), Apple clang 21.0.0, with only the iOS 26.5, iOS Simulator 26.5 and macOS 26.5 SDKs. `/usr/bin/perl` 5.34.1 and `/usr/bin/ruby` 2.6.10. Homebrew `perl` and `python3` come first on the default `PATH`, so builds were run with `PATH=/usr/bin:/bin:/usr/sbin:/sbin`. cmake is 4.0.3 and ninja isn't installed.

## Ledger

| ID | Kind | Observation | Source path | Resolution |
|---|---|---|---|---|
| WK-B1 | build order | `build-webkit`, 2026-12-08, 29 s, exit 65: JavaScriptCore's *Generate Unified Sources* ran before WTF had installed `usr/local/include/wtf/Scripts/generate-unified-source-bundles.rb`, which gave a ruby `LoadError`. A retry failed the same way. | `Source/JavaScriptCore` (script phase), `Source/WTF` (header install) | observed. Building the `WTF` scheme first installs the scripts, so this goes away once WK-B2 is fixed. It's probably a side effect of the Xcode 26 build system (unresolved) |
| WK-B2 | compiler | Building the `WTF` scheme directly with `xcodebuild` fails with `-Werror,-Wdeprecated-literal-operator`, 94 hits. The `build-webkit` run after it stopped at WK-B3 first, so whether `build-webkit` hits this too is unverified. Detail: clang 21 rejects `operator"" _s` and similar forms (whitespace before the identifier). The first failing unit is `Source/WTF/wtf/cocoa/WorkQueueCocoa.cpp` | `Source/WTF/wtf/Seconds.h`, `wtf/text/ASCIILiteral.h`, `wtf/text/WTFString.h` | observed. Two options: (a) the toolchain the revision was built with (Xcode 16.0 with the iOS 18.0 SDK), whose availability on macOS 26.5.1 is unresolved; (b) a mechanical source fix (`operator""_s`), recorded as a patch against the pinned commit. (a) is preferred, so the baseline stays upstream |
| WK-B3 | toolchain | ANGLE: `cannot execute tool 'metal' due to missing Metal Toolchain` | `Source/ThirdParty/ANGLE/src/libANGLE/renderer/metal/shaders/mtl_internal_shaders_autogen.metal` | **resolved** 2026-12-08: owner approved `xcodebuild -downloadComponent MetalToolchain` (Metal Toolchain 17F109, 687.9 MB). The next `build-webkit` run compiled the shader without error |
| WK-B4 | SDK | `warning: can't find additional SDK .../WebKitLibraries/SDKs/iphoneos26.0-additions.sdk`. The tree only ships additions for the SDKs of its own era | `WebKitLibraries/SDKs` | observed as a warning. With the matching SDK (WK-B2 a) it should go away (proposed) |
| WK-B5 | deployment | An iOS 16 target needs a deployment-target override, and every `HAVE`/`USE` that requires iOS 17 or 18 has to be resolved one by one | `Source/WTF/wtf/PlatformHave.h`, `PlatformUse.h`, `PlatformEnableCocoa.h` | unresolved. Start this only after a clean baseline exists (no mass flag edits) |
| WK-B6 | install | The upstream page says device builds can't be installed on embedded devices | [webkit.org/building-webkit](https://webkit.org/building-webkit/) | documented upstream. Needs a Zircon loading path: a test host plus process spawn under the jailbreak (Track B) |
| WK-B7 | runtime | The XPC services (WebContent, Networking, GPU), their entitlements and their service names against iOS 16's launchd | `Source/WebKit/Configurations/BaseXPCService.xcconfig` and others | unresolved. Needs the device |
| WK-B8 | build order | `build-webkit` after WK-B3 (24.6 s, exit 65): WebInspectorUI *Copy User Interface Resources* failed with `Copy of InspectorBackendCommands.js failed: No such file or directory`, because JavaScriptCore hadn't generated it yet | `Source/WebInspectorUI/Scripts/copy-user-interface-resources.pl:183`, JSC derived sources | observed. Same pattern as WK-B1: Xcode 26's scheduler doesn't respect this tree's implicit order. Expected to go away with the matching toolchain (WK-B2 a). Building in dependency order (WTF → bmalloc → JavaScriptCore → rest) is the fallback, but WTF then stops at WK-B2 |
| WK-B2 fix | patch | Patched locally (commits 67c04eeef and the following one in `~/zircon-refs/webkit-safari18`): `operator"" _x` → `operator""_x` (20 sites, 7 files), plus `UNUSED_VARIABLE(error)` in `wtf/posix/ThreadingPOSIX.cpp`. With these, **WTF and bmalloc build** for iphoneos with Xcode 26.6 (ordered build, 2026-12-08) | `Source/WTF`, `Source/WebCore/platform/LayoutUnit.h`, others | observed |
| WK-B9 | compiler | JavaScriptCore with clang 21: `-Wunused-private-field` ×5 (`jit/JITSafepoint.h` and others), `-Wmissing-template-arg-list-after-template-kw` (`wasm/WasmTypeDefinition.h`) | `Source/JavaScriptCore` | observed. Mechanical source fixes |
| WK-B10 | SDK | Public iOS 26.5 SDK: `'objc/objc-runtime.h' file not found` (`API/JSWrapperMap.h`), `xpc_connection_create_mach_service` unavailable on iOS (`inspector/remote/cocoa/RemoteInspectorCocoa.mm`), `readline/history.h` not found (`jsc.cpp`, the shell tool) | `Source/JavaScriptCore` | observed. The tree expects headers that the public iOS SDK doesn't provide. Each needs a recorded decision: a public header replacement, an adapter, or leaving out the tool |

Every unresolved symbol, framework, compile error and launch failure found later gets a row here with its source path and one resolution: an older implementation, a scoped adapter, a portable upstream implementation, a tested backport, or explicitly unsupported.

## Demonstrated site needs (why Track A)

In the iOS 16.1 simulator (Safari 16.1), the reduced fixture `othertweaks/safari/repro/features.html` showed that range media query syntax is rejected and that import maps aren't supported (see `safari-repro.md`). GitHub needs both. Its CSP rules out a page-side import map shim, so the fix has to come from the engine. This is simulator evidence. Device evidence comes next.

## Gates

| Gate | Status |
|---|---|
| 1 Reproducible build | **blocked** on Xcode 26.6: WK-B8 (and WK-B1) in `build-webkit`, and WK-B2 in a direct WTF build. WK-B3 is resolved |
| 2–6 | not started (each depends on gate 1 and on the device) |
