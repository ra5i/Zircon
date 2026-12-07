# Zircon Libraries changes

Newest first. The first section is shown in Sileo and Zebra.

## 0.0.2

- Gemini: fixed the crash when signing in or signing up on iOS 16 (a Swift type name the iOS 16 runtime could not read).
- UIKit: trait subscripts for Bool, CGFloat and RawRepresentable traits, trait overrides on window scenes, and contains/remove on trait overrides.
- SwiftUI: real spring math (value, velocity, settling time), ScrollPosition, list section spacing, form/page/fitted presentation sizing, the highlight hover effect, scroll-view coordinate spaces and representable animations, instead of stops.
- Swift: RangeSet union, subtraction and subset checks; AsyncThrowingStream.makeStream now matches the throwing form apps use.
- 934 Swift API symbols now run real code; the rest stay as safe stops.
- New coverage database (library/coverage) listing, for 13 popular apps, every symbol iOS 16.1 still lacks, so new app support can be planned.
