// SwiftUI types that iOS 17/18 inlinable modifiers construct in app code
// (@frozen / @usableFromInline in the SDK interface). Stored properties are
// in the SDK's order and types: apps build these values directly.
import SwiftUI

// .transaction(value:_:) (iOS 17): the transform runs on every transaction
// (iOS 16 has no value-scoped transaction modifier).
@frozen public struct _ValueTransactionModifier<Value: Equatable>: ViewModifier {
    public var value: Value
    public var transform: (inout Transaction) -> Void
    @inlinable public init(value: Value, transform: @escaping (inout Transaction) -> Void) {
        self.value = value; self.transform = transform
    }
    public func body(content: Content) -> some View { content.transaction(transform) }
}

// .geometryGroup() (iOS 17): no geometry isolation on iOS 16.
@frozen public struct _GeometryGroupEffect: Equatable, ViewModifier {
    public init() {}
    public func body(content: Content) -> some View { content }
}

// .containerValue(_:_:) (iOS 18): container values are not read on iOS 16.
@frozen public struct _ContainerValueWritingModifier<Value>: ViewModifier {
    public var keyPath: WritableKeyPath<ContainerValues, Value>
    public var value: Value
    public init(keyPath: WritableKeyPath<ContainerValues, Value>, value: Value) { self.keyPath = keyPath; self.value = value }
    public func body(content: Content) -> some View { content }
}
public struct ContainerValues {}

// .textRenderer(_:) (iOS 17): text draws normally.
@frozen public struct _TextRendererViewModifier<Renderer: TextRenderer>: ViewModifier {
    @usableFromInline var renderer: Renderer
    public init(renderer: Renderer) { self.renderer = renderer }
    public func body(content: Content) -> some View { content }
}

// .safeAreaPadding(_:_:) (iOS 17): applied as padding on the given edges.
public struct SafeAreaPaddingModifier: ViewModifier {
    let edges: Edge.Set
    let insets: EdgeInsets?
    public init(edges: Edge.Set, insets: EdgeInsets?) { self.edges = edges; self.insets = insets }
    public func body(content: Content) -> some View {
        if let i = insets {
            content.padding(EdgeInsets(top: edges.contains(.top) ? i.top : 0, leading: edges.contains(.leading) ? i.leading : 0,
                                       bottom: edges.contains(.bottom) ? i.bottom : 0, trailing: edges.contains(.trailing) ? i.trailing : 0))
        } else {
            content.padding(edges)
        }
    }
}

// View trait keys used by iOS 17 list and selection modifiers.
public struct IsSelectionEnabledTraitKey: _ViewTraitKey {
    public static let defaultValue: Bool = true
}
public struct ListSectionSpacingTraitKey: _ViewTraitKey {
    public static var defaultValue: ListSectionSpacing? { nil }
}
public struct ListSectionSpacing: Sendable {
    let value: CGFloat?
    public static var `default`: ListSectionSpacing { ListSectionSpacing(value: nil) }
    public static var compact: ListSectionSpacing { ListSectionSpacing(value: 8) }
    public static func custom(_ spacing: CGFloat) -> ListSectionSpacing { ListSectionSpacing(value: spacing) }
}

// Text.LayoutKey (iOS 17), declared at top level; aliases.py exports it as
// SwiftUI.Text.LayoutKey. No text layouts are published on iOS 16.
public struct ZRTextLayoutKey: PreferenceKey, Sendable {
    public struct AnchoredLayout: Equatable {
        public var origin: Anchor<CGPoint>
        public var layout: ZRTextLayout
        public static func == (a: AnchoredLayout, b: AnchoredLayout) -> Bool { true }
    }
    public static var defaultValue: [AnchoredLayout] { [] }
    public static func reduce(value: inout [AnchoredLayout], nextValue: () -> [AnchoredLayout]) { value.append(contentsOf: nextValue()) }
}

// WindowGroup.init(id:title:lazyContent:): what `WindowGroup { ... }` compiles
// to with newer SDKs; mapped to iOS 16's public initializers.
extension WindowGroup {
    public init(id: String?, title: Text?, lazyContent: () -> Content) {
        switch (id, title) {
        case let (id?, title?): self.init(title, id: id, content: lazyContent)
        case let (id?, nil): self.init(id: id, content: lazyContent)
        case let (nil, title?): self.init(title, content: lazyContent)
        case (nil, nil): self.init(content: lazyContent)
        }
    }
}

// UIHostingController.safeAreaRegions (iOS 16.4): iOS 16.1 has no public way
// to change a hosting controller's safe-area regions; content keeps them.
extension UIHostingController {
    public var safeAreaRegions: SafeAreaRegions {
        get { .all }
        set { }
    }
}

// Generated asset symbols (iOS 17).
import ZRDeveloperToolsSupport
extension Image {
    public init(_ resource: ZRDeveloperToolsSupport.ImageResource) { self.init(resource.name, bundle: resource.bundle) }
}
extension Color {
    public init(_ resource: ZRDeveloperToolsSupport.ColorResource) { self.init(resource.name, bundle: resource.bundle) }
}

// UITraitBridgedEnvironmentKey (iOS 17): an environment key mirrored into a
// UIKit trait. iOS 16 has no custom traits, so the value lives only in the
// SwiftUI environment (the base EnvironmentKey requirement). `write` takes
// UIKit.UIMutableTraits in the SDK; that requirement stays unmatched here
// (its descriptor is the absolute-0 stub), and nothing here calls it.
public protocol UITraitBridgedEnvironmentKey: EnvironmentKey {
    static func read(from traitCollection: UITraitCollection) -> Value
}
extension EnvironmentValues {
    public subscript<K: UITraitBridgedEnvironmentKey>(key: K.Type) -> K.Value {
        get { zrEnvGet(self, K.self) }
        set { zrEnvSet(&self, K.self, newValue) }
    }
}
// Generic over EnvironmentKey only, so `self[key]` is SwiftUI's EnvironmentKey
// subscript and not the bridged-key subscript above (which would recurse).
@inline(never) func zrEnvGet<K: EnvironmentKey>(_ env: EnvironmentValues, _ key: K.Type) -> K.Value { env[key] }
@inline(never) func zrEnvSet<K: EnvironmentKey>(_ env: inout EnvironmentValues, _ key: K.Type, _ v: K.Value) { env[key] = v }
