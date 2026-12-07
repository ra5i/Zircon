# Zircon Libraries changes

Newest first. The first section is shown in Sileo and Zebra.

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
