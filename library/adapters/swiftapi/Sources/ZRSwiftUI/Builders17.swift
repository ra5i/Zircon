// Keyframe result builders, animator / scroll-transition / geometry-change
// modifiers, Transition helpers and Color.Resolved (iOS 17/18) for iOS 16.
// Signatures copy the SDK's (generic shapes must match the apps' references).
import SwiftUI

// MARK: Keyframe builders

@resultBuilder
public struct KeyframeTrackContentBuilder<Value: Animatable> {
    public static func buildExpression<K>(_ expression: K) -> K where Value == K.Value, K: KeyframeTrackContent { expression }
    public static func buildArray(_ components: [some KeyframeTrackContent<Value>]) -> some KeyframeTrackContent<Value> {
        components.first.map { AnyKeyframeContentBox($0) } ?? AnyKeyframeContentBox(nil)
    }
    public static func buildEither<First, Second>(first component: First) -> KeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second>
        where Value == First.Value, First: KeyframeTrackContent, Second: KeyframeTrackContent, First.Value == Second.Value { .first(component) }
    public static func buildEither<First, Second>(second component: Second) -> KeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second>
        where Value == First.Value, First: KeyframeTrackContent, Second: KeyframeTrackContent, First.Value == Second.Value { .second(component) }
    public static func buildPartialBlock<K>(first: K) -> K where Value == K.Value, K: KeyframeTrackContent { first }
    public static func buildPartialBlock(accumulated: some KeyframeTrackContent<Value>, next: some KeyframeTrackContent<Value>) -> some KeyframeTrackContent<Value> { accumulated }
    public static func buildBlock() -> some KeyframeTrackContent<Value> { AnyKeyframeContentBox<Value>(nil) }

    public enum Conditional<ConditionalValue, First: KeyframeTrackContent, Second: KeyframeTrackContent>: KeyframeTrackContent
        where ConditionalValue == First.Value, First.Value == Second.Value {
        case first(First), second(Second)
        public typealias Value = ConditionalValue
        public var body: Self { self }
    }
}

// Type-erased keyframe content (no keyframe engine on iOS 16).
public struct AnyKeyframeContentBox<Value: Animatable>: KeyframeTrackContent {
    let content: Any?
    init(_ content: Any?) { self.content = content }
    public var body: Self { self }
}

@resultBuilder
public struct KeyframesBuilder<Value> {
    public static func buildExpression<K>(_ expression: K) -> K where Value == K.Value, K: KeyframeTrackContent { expression }
    public static func buildArray(_ components: [some KeyframeTrackContent<Value>]) -> some KeyframeTrackContent<Value> where Value: Animatable {
        AnyKeyframeContentBox<Value>(components.first)
    }
    public static func buildEither<First, Second>(first component: First) -> KeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second>
        where Value == First.Value, First: KeyframeTrackContent, Second: KeyframeTrackContent, First.Value == Second.Value { .first(component) }
    public static func buildEither<First, Second>(second component: Second) -> KeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second>
        where Value == First.Value, First: KeyframeTrackContent, Second: KeyframeTrackContent, First.Value == Second.Value { .second(component) }
    public static func buildPartialBlock<K>(first: K) -> K where Value == K.Value, K: KeyframeTrackContent { first }
    public static func buildPartialBlock(accumulated: some KeyframeTrackContent<Value>, next: some KeyframeTrackContent<Value>) -> some KeyframeTrackContent<Value> { accumulated }
    public static func buildBlock() -> some KeyframeTrackContent<Value> where Value: Animatable { AnyKeyframeContentBox<Value>(nil) }
    public static func buildFinalResult<Content>(_ component: Content) -> KeyframeTrack<Value, Value, Content>
        where Value == Content.Value, Content: KeyframeTrackContent { KeyframeTrack() }
    public static func buildPartialBlock(accumulated: some Keyframes<Value>, next: some Keyframes<Value>) -> some Keyframes<Value> { accumulated }
}

// MARK: Animators and scroll transitions: content shown without the animation.

extension View {
    public nonisolated func phaseAnimator<Phase>(_ phases: some Sequence<Phase>, trigger: some Equatable,
        @ViewBuilder content: @escaping (PlaceholderContentView<Self>, Phase) -> some View,
        animation: @escaping (Phase) -> Animation? = { _ in .default }) -> some View where Phase: Equatable { self }
    public nonisolated func phaseAnimator<Phase>(_ phases: some Sequence<Phase>,
        @ViewBuilder content: @escaping (PlaceholderContentView<Self>, Phase) -> some View,
        animation: @escaping (Phase) -> Animation? = { _ in .default }) -> some View where Phase: Equatable { self }
    public nonisolated func keyframeAnimator<Value>(initialValue: Value, trigger: some Equatable,
        @ViewBuilder content: @escaping @Sendable (PlaceholderContentView<Self>, Value) -> some View,
        @KeyframesBuilder<Value> keyframes: @escaping (Value) -> some Keyframes<Value>) -> some View { self }
    public nonisolated func keyframeAnimator<Value>(initialValue: Value, repeating: Bool = true,
        @ViewBuilder content: @escaping @Sendable (PlaceholderContentView<Self>, Value) -> some View,
        @KeyframesBuilder<Value> keyframes: @escaping (Value) -> some Keyframes<Value>) -> some View { self }
    public nonisolated func scrollTransition(_ configuration: ScrollTransitionConfiguration = .interactive, axis: Axis? = nil,
        transition: @escaping @Sendable (EmptyVisualEffect, ScrollTransitionPhase) -> some VisualEffect) -> some View { self }
    public nonisolated func scrollTransition(topLeading: ScrollTransitionConfiguration, bottomTrailing: ScrollTransitionConfiguration,
        axis: Axis? = nil, transition: @escaping @Sendable (EmptyVisualEffect, ScrollTransitionPhase) -> some VisualEffect) -> some View { self }

    // onGeometryChange (iOS 18 / back-deployed): measured with a background
    // GeometryReader; action(old, new) runs when the transformed value changes.
    // Signature as in the SDK the apps were built with (no Sendable requirements).
    public nonisolated func onGeometryChange<T>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
        action: @escaping (T, T) -> Void) -> some View where T: Equatable {
        background(GeometryReader { proxy in
            ZRGeometryChangeReporter(value: transform(proxy), action: action)
        })
    }
}

struct ZRGeometryChangeReporter<T: Equatable>: View {
    let value: T
    let action: (T, T) -> Void
    var body: some View {
        Color.clear.onChange(of: value) { [value] new in action(value, new) }
    }
}

public struct ScrollTransitionConfiguration: Sendable {
    public static var interactive: ScrollTransitionConfiguration { ScrollTransitionConfiguration() }
    public static var identity: ScrollTransitionConfiguration { ScrollTransitionConfiguration() }
    public static func animated(_ animation: Animation = .default) -> ScrollTransitionConfiguration { ScrollTransitionConfiguration() }
    public func threshold(_ threshold: ScrollTransitionConfiguration.Threshold) -> ScrollTransitionConfiguration { self }
    public struct Threshold: Sendable {
        public static var visible: Threshold { Threshold() }
        public static var hidden: Threshold { Threshold() }
        public static func visible(_ amount: Double) -> Threshold { Threshold() }
    }
}
public enum ScrollTransitionPhase: Hashable, Sendable {
    case topLeading, identity, bottomTrailing
    public var isIdentity: Bool { self == .identity }
    public var value: Double { self == .identity ? 0 : (self == .topLeading ? -1 : 1) }
}

// MARK: Transition helpers

extension Transition {
    public func animation(_ animation: Animation?) -> some Transition { self }
    public func combined<T>(with other: T) -> some Transition where T: Transition { self }
    public func apply<V>(content: V, phase: TransitionPhase) -> some View where V: View { content }
}

// MARK: Color.Resolved (iOS 17), declared at top level; exported as SwiftUI.Color.Resolved.

@frozen public struct ZRColorResolved: Hashable, Sendable {
    public var linearRed: Float
    public var linearGreen: Float
    public var linearBlue: Float
    public var opacity: Float
    static func toLinear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
    static func toSRGB(_ c: Float) -> Float { c <= 0.0031308 ? c * 12.92 : 1.055 * powf(c, 1 / 2.4) - 0.055 }
    public init(colorSpace: Color.RGBColorSpace = .sRGB, red: Float, green: Float, blue: Float, opacity: Float = 1) {
        if colorSpace == .sRGBLinear {
            linearRed = red; linearGreen = green; linearBlue = blue
        } else {
            linearRed = Self.toLinear(red); linearGreen = Self.toLinear(green); linearBlue = Self.toLinear(blue)
        }
        self.opacity = opacity
    }
    public var red: Float { get { Self.toSRGB(linearRed) } set { linearRed = Self.toLinear(newValue) } }
    public var green: Float { get { Self.toSRGB(linearGreen) } set { linearGreen = Self.toLinear(newValue) } }
    public var blue: Float { get { Self.toSRGB(linearBlue) } set { linearBlue = Self.toLinear(newValue) } }
    public var cgColor: CGColor { CGColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(opacity)) }
}

// Color.resolve(in:) (iOS 17): resolved through UIKit for the environment's
// color scheme.
func zrResolveColor(_ color: Color, _ env: EnvironmentValues) -> ZRColorResolved {
    let traits = UITraitCollection(userInterfaceStyle: env.colorScheme == .dark ? .dark : .light)
    let ui = UIColor(color).resolvedColor(with: traits)
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    ui.getRed(&r, green: &g, blue: &b, alpha: &a)
    return ZRColorResolved(red: Float(r), green: Float(g), blue: Float(b), opacity: Float(a))
}
