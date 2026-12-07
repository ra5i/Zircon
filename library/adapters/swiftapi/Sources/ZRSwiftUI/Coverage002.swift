// Zircon Libraries 0.0.2: SwiftUI members found trapping in apps by tools/coverage_scan.py.
import SwiftUI
import UIKit

// Constrained static members (Apple declares them in `where Self == X` extensions).
extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// The nearest enclosing scroll view. iOS 16 has no such space; a name no view uses
    /// resolves like the global space.
    public static var scrollView: NamedCoordinateSpace { NamedCoordinateSpace(name: "_ZirconScrollView") }
    public static func scrollView(axis: Axis) -> NamedCoordinateSpace { NamedCoordinateSpace(name: "_ZirconScrollView") }
}

extension PresentationSizing where Self == FormPresentationSizing {
    public static var form: FormPresentationSizing { FormPresentationSizing() }
}
extension PresentationSizing where Self == PagePresentationSizing {
    public static var page: PagePresentationSizing { PagePresentationSizing() }
}
extension PresentationSizing where Self == FittedPresentationSizing {
    public static var fitted: FittedPresentationSizing { FittedPresentationSizing() }
}
extension AutomaticPresentationSizing: PresentationSizing {}
extension PresentationSizing where Self == AutomaticPresentationSizing {
    public static var automatic: AutomaticPresentationSizing { AutomaticPresentationSizing(_zr: ()) }
}

extension HighlightHoverEffect: CustomHoverEffect {}
extension CustomHoverEffect where Self == HighlightHoverEffect {
    public static var highlight: HighlightHoverEffect { HighlightHoverEffect(_zr: ()) }
}

// Spring math (iOS 17): a damped harmonic oscillator moving from zero toward `target`.
extension Spring {
    public init(response: Double, dampingRatio: Double) {
        self.init(duration: response, bounce: 1 - dampingRatio)
    }

    /// (position factor, velocity factor) for a unit displacement released at rest and a unit
    /// initial velocity from rest: x(t) = a(t)·x0 + b(t)·v0.
    private func factors(_ t: Double) -> (a: Double, b: Double) {
        let w = 2 * Double.pi / Swift.max(duration, 0.0001)
        let z = 1 - bounce
        if abs(z - 1) < 1e-6 {
            let e = exp(-w * t)
            return (e * (1 + w * t), t * e)
        } else if z < 1 {
            let wd = w * (1 - z * z).squareRoot(), e = exp(-z * w * t)
            return (e * (cos(wd * t) + (z * w / wd) * sin(wd * t)), e * sin(wd * t) / wd)
        } else {
            let s = (z * z - 1).squareRoot(), r1 = -w * (z - s), r2 = -w * (z + s)
            let e1 = exp(r1 * t), e2 = exp(r2 * t)
            return ((r2 * e1 - r1 * e2) / (r2 - r1), (e1 - e2) / (r1 - r2))
        }
    }

    public func value<V: VectorArithmetic>(target: V, initialVelocity: V = .zero, time: TimeInterval) -> V {
        let (a, b) = factors(time)
        var moved = target; moved.scale(by: 1 - a)
        var push = initialVelocity; push.scale(by: b)
        return moved + push
    }

    public func velocity<V: VectorArithmetic>(target: V, initialVelocity: V = .zero, time: TimeInterval) -> V {
        let h = 1e-4
        var d = value(target: target, initialVelocity: initialVelocity, time: time + h)
            - value(target: target, initialVelocity: initialVelocity, time: Swift.max(time - h, 0))
        d.scale(by: 1 / (time >= h ? 2 * h : time + h))
        return d
    }

    public func settlingDuration<V: VectorArithmetic>(target: V, initialVelocity: V = .zero, epsilon: Double) -> TimeInterval {
        let step = Swift.max(duration, 0.01) / 60
        var t = 0.0
        while t < 60 {
            let off = target - value(target: target, initialVelocity: initialVelocity, time: t)
            let vel = velocity(target: target, initialVelocity: initialVelocity, time: t)
            if off.magnitudeSquared.squareRoot() < epsilon && vel.magnitudeSquared.squareRoot() < epsilon { return t }
            t += step
        }
        return t
    }
}

extension ScrollPosition {
    public init<ID: Hashable & Sendable>(idType: ID.Type) { self.init(_zr: ()) }
    public init<ID: Hashable & Sendable>(idType: ID.Type, edge: Edge) { self.init(_zr: ()) }
}

struct ZRListSectionSpacingKey: EnvironmentKey { static let defaultValue: ListSectionSpacing? = nil }
extension EnvironmentValues {
    public var listSectionSpacing: ListSectionSpacing? {
        get { self[ZRListSectionSpacingKey.self] } set { self[ZRListSectionSpacingKey.self] = newValue }
    }
}

extension UIViewRepresentableContext {
    /// Runs `changes` inside a UIKit animation when the current transaction animates.
    public func animate(changes: () -> Void, completion: (() -> Void)? = nil) {
        guard transaction.animation != nil, !transaction.disablesAnimations else {
            changes(); completion?(); return
        }
        withoutActuallyEscaping(changes) { run in
            UIView.animate(withDuration: 0.35, delay: 0, options: [.beginFromCurrentState], animations: run) { _ in completion?() }
        }
    }
}

extension UIViewControllerRepresentable {
    public static func _layoutOptions(_ provider: UIViewControllerType) -> _PlatformViewRepresentableLayoutOptions {
        _PlatformViewRepresentableLayoutOptions(rawValue: 0)
    }
}
