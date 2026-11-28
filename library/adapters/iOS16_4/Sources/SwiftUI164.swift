// ZirconiOS164Compat — APIs Instagram 457 needs before its iOS 16.4 availability
// gates can be enabled on iOS 16.1 (availability-override step 16.4).
// Each public entry point is exported under Apple's exact mangled name via
// linker -alias (build.sh). Built with -enable-library-evolution so resilient
// value types use the same (indirect) calling convention as SwiftUI's.
// Semantics on iOS 16.1 (documented in README): closest available behaviour,
// otherwise an identity modifier (no visual effect) — never a crash.

import SwiftUI
import UIKit

// MARK: ButtonBorderShape.circle (iOS 16.4) -> .capsule (identical for square buttons)
@available(iOS 15.0, *)
extension ButtonBorderShape {
    public static var _zircon_circle: ButtonBorderShape { .capsule }
}

// MARK: ScrollBounceBehavior (iOS 16.4)
public struct ScrollBounceBehavior {
    let raw: Int
    public static var basedOnSize: ScrollBounceBehavior { ScrollBounceBehavior(raw: 1) }
}

// MARK: PresentationBackgroundInteraction (iOS 16.4)
public struct PresentationBackgroundInteraction {
    let raw: Int
    public static var enabled: PresentationBackgroundInteraction { PresentationBackgroundInteraction(raw: 1) }
}

extension View {
    /// -> View.scrollBounceBehavior(_:axes:)   (no iOS 16.1 equivalent: identity)
    public func _zircon_scrollBounceBehavior(_ behavior: ScrollBounceBehavior, axes: Axis.Set) -> some View { self }

    /// -> View.presentationBackground<S: ShapeStyle>(_:)   (no iOS 16.1 equivalent: identity)
    public func _zircon_presentationBackground<S: ShapeStyle>(_ style: S) -> some View { self }

    /// -> View.presentationBackgroundInteraction(_:)   (no iOS 16.1 equivalent: identity)
    public func _zircon_presentationBackgroundInteraction(_ interaction: PresentationBackgroundInteraction) -> some View { self }
}

// MARK: UIHostingController.safeAreaRegions setter (iOS 16.4) — no public 16.1 equivalent: ignored
extension UIHostingController {
    public var _zircon_safeAreaRegions: SafeAreaRegions {
        get { .all }
        set { }
    }
}
