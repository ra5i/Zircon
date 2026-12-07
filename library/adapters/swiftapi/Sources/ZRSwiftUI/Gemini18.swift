// iOS 17/18 SwiftUI APIs used by Gemini 1.2026 on its normal screens, with iOS 16 behaviour.
import SwiftUI
import UIKit
import ZRConcurrency

// MARK: Feedback, focus, keys

extension View {
    /// Plays the system impact haptic whenever `trigger` changes (iOS 16 has no SensoryFeedback).
    public nonisolated func sensoryFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View {
        onChange(of: trigger) { _ in UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }
    /// iOS 16 draws no focus effect on iPhone; nothing to disable.
    public nonisolated func focusEffectDisabled(_ disabled: Bool = true) -> some View { self }
    /// Focus interactions are a hardware-keyboard / visionOS feature; the view is unchanged.
    public nonisolated func focusable(_ isFocusable: Bool = true, interactions: FocusInteractions) -> some View { self }
    /// Key presses come from a hardware keyboard, which iOS 16 SwiftUI does not route to views.
    @available(iOS 17, *)
    public nonisolated func onKeyPress(keys: Set<KeyEquivalent>, phases: KeyPress.Phases,
                                       action: @escaping (KeyPress) -> KeyPress.Result) -> some View { self }
    public nonisolated func onKeyPress(_ key: KeyEquivalent, action: @escaping () -> KeyPress.Result) -> some View { self }
    /// Sheet background (iOS 16.4+): drawn behind the sheet's content instead.
    public nonisolated func presentationBackground<V: View>(alignment: Alignment = .center,
                                                            @ViewBuilder content: () -> V) -> some View {
        background(alignment: alignment) { content().ignoresSafeArea() }
    }
    /// The popover entry points the iOS 18 SDK's popover(...) inlines into apps.
    public nonisolated func popoverCore<Content: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor,
                                                       arrowEdges: Edge.Set?, isDetachable: Bool,
                                                       content: @escaping () -> Content) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor, arrowEdge: zrEdge(arrowEdges), content: content)
    }
    public nonisolated func popoverCore<Item: Identifiable, Content: View>(item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor,
                                                                           arrowEdges: Edge.Set?,
                                                                           content: @escaping (Item) -> Content) -> some View {
        popover(item: item, attachmentAnchor: attachmentAnchor, arrowEdge: zrEdge(arrowEdges), content: content)
    }
}

private func zrEdge(_ set: Edge.Set?) -> Edge {
    guard let set else { return .top }
    if set.contains(.top) { return .top }
    if set.contains(.bottom) { return .bottom }
    if set.contains(.leading) { return .leading }
    if set.contains(.trailing) { return .trailing }
    return .top
}

public struct FocusInteractions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static var activate: FocusInteractions { FocusInteractions(rawValue: 1) }
    public static var edit: FocusInteractions { FocusInteractions(rawValue: 2) }
    public static var automatic: FocusInteractions { [.activate, .edit] }
}

extension KeyPress {
    public var key: KeyEquivalent { KeyEquivalent(" ") }
}
extension KeyPress.Phases {
    public static var `repeat`: KeyPress.Phases { KeyPress.Phases(_zr: ()) }
}

// MARK: Content unavailable (iOS 17)

public struct ContentUnavailableView<Label: View, Description: View, Actions: View>: View {
    let label: Label, description: Description, actions: Actions
    public init(@ViewBuilder label: () -> Label, @ViewBuilder description: () -> Description = { EmptyView() },
                @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.label = label(); self.description = description(); self.actions = actions()
    }
    public var body: some View {
        VStack(spacing: 12) {
            label.font(.title2.weight(.semibold)).imageScale(.large)
            description.font(.subheadline).foregroundColor(.secondary)
            actions
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

public struct SearchUnavailableContent {
    public struct Label: View {
        public var body: some View { SwiftUI.Label("No Results", systemImage: "magnifyingglass") }
    }
    public struct Description: View {
        let text: String
        public var body: some View { Text(text.isEmpty ? "Check the spelling or try a new search."
                                          : "No results for \u{201C}\(text)\u{201D}. Check the spelling or try a new search.") }
    }
    public struct Actions: View {
        public var body: some View { EmptyView() }
    }
}

extension ContentUnavailableView where Label == SearchUnavailableContent.Label,
                                       Description == SearchUnavailableContent.Description,
                                       Actions == SearchUnavailableContent.Actions {
    public static func search(text: String) -> ContentUnavailableView {
        ContentUnavailableView(label: { SearchUnavailableContent.Label() },
                               description: { SearchUnavailableContent.Description(text: text) },
                               actions: { SearchUnavailableContent.Actions() })
    }
    public static var search: ContentUnavailableView { search(text: "") }
}

// MARK: Phase animator (iOS 17): shows the first phase; iOS 16 has no phase-driven animation.

public struct PhaseAnimator<Phase: Equatable, Content: View>: View {
    let phase: Phase?, content: (Phase) -> Content
    public init<Phases: Sequence>(_ phases: Phases, @ViewBuilder content: @escaping (Phase) -> Content,
                                  animation: @escaping (Phase) -> Animation? = { _ in .default }) where Phase == Phases.Element {
        self.phase = phases.first(where: { _ in true }); self.content = content
    }
    public var body: some View {
        if let phase { content(phase) }
    }
}

// MARK: Text selection (iOS 18): the selection binding is kept but not driven on iOS 16.

public struct TextSelection {
    public enum Indices {
        case selection(Range<String.Index>)
        case multiSelection(ZRConcurrency.RangeSet<String.Index>)
    }
    public var indices: Indices
    public init(range: Range<String.Index>) { indices = .selection(range) }
    public init(ranges: ZRConcurrency.RangeSet<String.Index>) { indices = .multiSelection(ranges) }
    public init(insertionPoint: String.Index) { indices = .selection(insertionPoint..<insertionPoint) }
}

extension TextField where Label == Text {
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, selection: Binding<TextSelection?>,
                                   prompt: Text? = nil, axis: Axis? = nil) {
        self.init(title, text: text, prompt: prompt, axis: axis ?? .horizontal)
    }
}

// MARK: Dynamic range (iOS 17): iOS 16 always draws standard range.

public struct ZRImageDynamicRange: Hashable, Sendable {
    let level: Int
    public static var standard: ZRImageDynamicRange { ZRImageDynamicRange(level: 0) }
    public static var constrainedHigh: ZRImageDynamicRange { ZRImageDynamicRange(level: 1) }
    public static var high: ZRImageDynamicRange { ZRImageDynamicRange(level: 2) }
}
struct ZRAllowedDynamicRangeKey: EnvironmentKey { static let defaultValue: ZRImageDynamicRange? = nil }
extension EnvironmentValues {
    public var allowedDynamicRange: ZRImageDynamicRange? {
        get { self[ZRAllowedDynamicRangeKey.self] } set { self[ZRAllowedDynamicRangeKey.self] = newValue }
    }
}

// MARK: Springs and scrolling

extension Spring {
    /// Physical parameters to the duration/bounce form this type stores.
    public init(mass: Double = 1.0, stiffness: Double, damping: Double, allowOverDamping: Bool = false) {
        let w = (stiffness / mass).squareRoot()
        var bounce = 1 - damping / (2 * (stiffness * mass).squareRoot())
        if !allowOverDamping { bounce = Swift.max(bounce, 0) }
        self.init(duration: 2 * .pi / w, bounce: bounce)
    }
    public var mass: Double { 1.0 }
    public var stiffness: Double { let w = 2 * .pi / duration; return w * w }
}

extension ScrollBounceBehavior {
    public static var automatic: ScrollBounceBehavior { ScrollBounceBehavior(_zr: ()) }
}
extension ScrollPosition {
    public mutating func scrollTo(x: CGFloat) { }
}

/// Paging needs scroll-target support iOS 16 lacks; targets are left where the user lets go.
public struct PagingScrollTargetBehavior: ScrollTargetBehavior {
    public init() {}
    public func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {}
}
