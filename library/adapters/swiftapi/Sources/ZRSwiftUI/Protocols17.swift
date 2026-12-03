// iOS 17/18 SwiftUI protocol families and the concrete types apps' metadata
// references, for iOS 16. Protocol requirements and associated types follow
// Apple's declarations (from the SDK symbol graph) so that apps' own
// conformances bind to these requirement descriptors; result-builder
// attributes are omitted (they do not take part in symbol names).
// iOS 16 has no transition / visual-effect / keyframe / scroll-target engines:
// these types render their content unchanged.
import SwiftUI

// MARK: Transitions (iOS 17)

public enum TransitionPhase: Hashable, Sendable {
    case willAppear, identity, didDisappear
    public var isIdentity: Bool { self == .identity }
    public var value: Double { self == .identity ? 0 : (self == .willAppear ? -1 : 1) }
}

public struct TransitionProperties: Sendable {
    public var hasMotion: Bool
    public init(hasMotion: Bool = true) { self.hasMotion = hasMotion }
}

public struct PlaceholderContentView<Value>: View {
    public var body: some View { EmptyView() }
}

public protocol Transition {
    associatedtype Body: View
    func body(content: Self.Content, phase: TransitionPhase) -> Self.Body
    static var properties: TransitionProperties { get }
}
extension Transition {
    public typealias Content = PlaceholderContentView<Self>
    public static var properties: TransitionProperties { TransitionProperties() }
}

public struct IdentityTransition: Transition {
    public init() {}
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}
public struct OpacityTransition: Transition {
    public init() {}
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}
public struct MoveTransition: Transition {
    public var edge: Edge
    public init(edge: Edge) { self.edge = edge }
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}
public struct OffsetTransition: Transition {
    public var offset: CGSize
    public init(_ offset: CGSize) { self.offset = offset }
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}
public struct PushTransition: Transition {
    public var edge: Edge
    public init(edge: Edge) { self.edge = edge }
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}
public struct ScaleTransition: Transition {
    public var scale: Double
    public var anchor: UnitPoint
    public init(_ scale: Double, anchor: UnitPoint = .center) { self.scale = scale; self.anchor = anchor }
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}
public struct BlurReplaceTransition: Transition {
    public struct Configuration: Equatable, Sendable {
        public static var downUp: Configuration { Configuration() }
        public static var upUp: Configuration { Configuration() }
    }
    public var configuration: Configuration
    public init(configuration: Configuration) { self.configuration = configuration }
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}

extension AnyTransition {
    // iOS 16 shows a custom Transition as the opacity transition.
    public init<T: Transition>(_ transition: T) { self = .opacity }
}

// MARK: Visual effects (iOS 17)

public protocol VisualEffect: Sendable, Animatable {}
public struct EmptyVisualEffect: VisualEffect {
    public init() {}
    public typealias AnimatableData = EmptyAnimatableData
    public var animatableData: EmptyAnimatableData { get { EmptyAnimatableData() } set {} }
}

// MARK: Keyframes (iOS 17)

public protocol KeyframeTrackContent<Value> {
    associatedtype Value: Animatable
    associatedtype Body: KeyframeTrackContent
    var body: Self.Body { get }
}
public protocol Keyframes<Value> {
    associatedtype Value
    associatedtype Body: Keyframes
    var body: Self.Body { get }
}
public struct LinearKeyframe<Value: Animatable>: KeyframeTrackContent {
    public var to: Value
    public init(_ to: Value, duration: TimeInterval, timingCurve: UnitCurve = .linear) { self.to = to }
    public var body: LinearKeyframe<Value> { self }
}
public struct CubicKeyframe<Value: Animatable>: KeyframeTrackContent {
    public var to: Value
    public init(_ to: Value, duration: TimeInterval, startVelocity: Value? = nil, endVelocity: Value? = nil) { self.to = to }
    public var body: CubicKeyframe<Value> { self }
}
public struct SpringKeyframe<Value: Animatable>: KeyframeTrackContent {
    public var to: Value
    public init(_ to: Value, duration: TimeInterval? = nil, spring: Spring = Spring(), startVelocity: Value? = nil) { self.to = to }
    public var body: SpringKeyframe<Value> { self }
}
public struct MoveKeyframe<Value: Animatable>: KeyframeTrackContent {
    public var to: Value
    public init(_ to: Value) { self.to = to }
    public var body: MoveKeyframe<Value> { self }
}
public struct KeyframeTrack<Root, Value, Content: KeyframeTrackContent>: Keyframes where Value == Content.Value {
    public var body: KeyframeTrack<Root, Value, Content> { self }
}
// The animator shows its content at the initial value (no keyframe timeline on iOS 16).
public struct KeyframeAnimator<Value, KeyframePath: Keyframes, Content: View>: View where Value == KeyframePath.Value {
    let initialValue: Value
    let content: (Value) -> Content
    public var body: some View { content(initialValue) }
}

public struct UnitCurve: Hashable, Sendable {
    let c1: UnitPoint, c2: UnitPoint
    public static func bezier(startControlPoint: UnitPoint, endControlPoint: UnitPoint) -> UnitCurve {
        UnitCurve(c1: startControlPoint, c2: endControlPoint)
    }
    public static var linear: UnitCurve { UnitCurve(c1: UnitPoint(x: 0, y: 0), c2: UnitPoint(x: 1, y: 1)) }
    public static var easeInOut: UnitCurve { .bezier(startControlPoint: UnitPoint(x: 0.42, y: 0), endControlPoint: UnitPoint(x: 0.58, y: 1)) }
    public static var easeIn: UnitCurve { .bezier(startControlPoint: UnitPoint(x: 0.42, y: 0), endControlPoint: UnitPoint(x: 1, y: 1)) }
    public static var easeOut: UnitCurve { .bezier(startControlPoint: UnitPoint(x: 0, y: 0), endControlPoint: UnitPoint(x: 0.58, y: 1)) }
    // Cubic Bezier from (0,0) to (1,1); value at progress x found by bisection.
    public func value(at progress: Double) -> Double {
        let x = Swift.min(1, Swift.max(0, progress))
        func bez(_ t: Double, _ a: Double, _ b: Double) -> Double { 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t }
        var lo = 0.0, hi = 1.0
        for _ in 0..<40 { let m = (lo + hi) / 2; if bez(m, c1.x, c2.x) < x { lo = m } else { hi = m } }
        return bez((lo + hi) / 2, c1.y, c2.y)
    }
}

public struct Spring: Hashable, Sendable {
    public var duration: TimeInterval
    public var bounce: Double
    public init(duration: TimeInterval = 0.5, bounce: Double = 0.0) { self.duration = duration; self.bounce = bounce }
}

// MARK: Presentation sizing (iOS 18)

public struct PresentationSizingRoot {}
public struct PresentationSizingContext {}
public protocol PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize
}
public struct FormPresentationSizing: PresentationSizing {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { .unspecified }
}
public struct PagePresentationSizing: PresentationSizing {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { .unspecified }
}
public struct FittedPresentationSizing: PresentationSizing {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { .unspecified }
}

// MARK: Scroll targets (iOS 17)

public struct ScrollTarget {
    public var rect: CGRect
    public var anchor: UnitPoint?
}
public struct ScrollTargetBehaviorContext {}
public struct ScrollTargetBehaviorPropertiesContext {}
public struct ScrollTargetBehaviorProperties {}
public protocol ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: Self.TargetContext)
    func properties(context: Self.PropertiesContext) -> Self.Properties
}
extension ScrollTargetBehavior {
    public typealias TargetContext = ScrollTargetBehaviorContext
    public typealias PropertiesContext = ScrollTargetBehaviorPropertiesContext
    public typealias Properties = ScrollTargetBehaviorProperties
    public func properties(context: PropertiesContext) -> Properties { ScrollTargetBehaviorProperties() }
}
public struct ViewAlignedScrollTargetBehavior: ScrollTargetBehavior {
    public struct LimitBehavior: Sendable {
        public static var automatic: LimitBehavior { LimitBehavior() }
        public static var always: LimitBehavior { LimitBehavior() }
        public static var never: LimitBehavior { LimitBehavior() }
    }
    public init(limitBehavior: LimitBehavior = .automatic) {}
    public func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {}
}

// MARK: Text rendering (iOS 17)

public struct TextProxy {
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { .zero }
}
public protocol TextRenderer: Animatable {
    func draw(layout: ZRTextLayout, in ctx: inout GraphicsContext)
    func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> CGSize
    var displayPadding: EdgeInsets { get }
}
extension TextRenderer {
    public func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> CGSize { text.sizeThatFits(proposal) }
    public var displayPadding: EdgeInsets { EdgeInsets() }
}
// Text.Layout, declared at top level (a nested declaration would be ambiguous
// with the SDK's); aliases.py exports it as SwiftUI.Text.Layout.
// Empty layout: iOS 16 does not expose text layout to renderers.
public struct ZRTextLayout: RandomAccessCollection {
    public struct Line: RandomAccessCollection {
        public var startIndex: Int { 0 }
        public var endIndex: Int { 0 }
        public subscript(i: Int) -> Run { zrUnavailable("Text.Layout.Line") }
    }
    public struct Run: RandomAccessCollection {
        public var startIndex: Int { 0 }
        public var endIndex: Int { 0 }
        public subscript(i: Int) -> RunSlice { zrUnavailable("Text.Layout.Run") }
    }
    public struct RunSlice {}
    public var startIndex: Int { 0 }
    public var endIndex: Int { 0 }
    public subscript(i: Int) -> Line { zrUnavailable("Text.Layout") }
    public var isTruncated: Bool { false }
}

// MARK: Navigation and matched transitions (iOS 18)

public protocol NavigationTransition {}
public struct ZoomNavigationTransition: NavigationTransition {}
extension NavigationTransition where Self == ZoomNavigationTransition {
    public static func zoom(sourceID: some Hashable, in namespace: Namespace.ID) -> ZoomNavigationTransition { ZoomNavigationTransition() }
}
public protocol MatchedTransitionSourceConfiguration: Sendable {}
public struct EmptyMatchedTransitionSourceConfiguration: MatchedTransitionSourceConfiguration {}

// MARK: Shape views (iOS 17)

public protocol ShapeView<Content>: View {
    associatedtype Content: Shape
    var shape: Self.Content { get }
}
public struct _ShapeView<Content: Shape, Style: ShapeStyle>: ShapeView {
    public var shape: Content
    public var style: Style
    public var fillStyle: FillStyle
    public var body: some View { shape.fill(style, style: fillStyle) }
}
// Same stored layout as the SDK's @frozen type (apps build it inline):
// (shape, view: ModifiedContent<_ShapeView<_StrokedShape<Inset>, Style>, _BackgroundModifier<Background>>).
@frozen public struct StrokeBorderShapeView<Content: InsettableShape, Style: ShapeStyle, Background: View>: ShapeView {
    public var shape: Content
    @usableFromInline var view: ModifiedContent<SwiftUI._ShapeView<_StrokedShape<Content.InsetShape>, Style>, _BackgroundModifier<Background>>
    public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        self.shape = shape
        view = ModifiedContent(content: SwiftUI._ShapeView(shape: _StrokedShape(shape: shape.inset(by: strokeStyle.lineWidth * 0.5), style: strokeStyle),
                                                         style: style, fillStyle: FillStyle(antialiased: isAntialiased)),
                               modifier: _BackgroundModifier(background: background))
    }
    public var body: some View { view }
}

