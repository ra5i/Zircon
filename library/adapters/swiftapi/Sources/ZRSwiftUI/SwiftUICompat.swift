// SwiftUI APIs from iOS 17/18 implemented with iOS 16 SwiftUI.
// Built as module ZRSwiftUI; build.sh exports every public symbol under the
// SwiftUI name it stands for (module name replaced in the demangled form).
import SwiftUI
import ZRObservation

// MARK: Coordinate spaces (iOS 17) -> CoordinateSpace enum (iOS 13)

public protocol CoordinateSpaceProtocol {
    var coordinateSpace: SwiftUI.CoordinateSpace { get }
}

public struct LocalCoordinateSpace: CoordinateSpaceProtocol {
    public init() {}
    public var coordinateSpace: SwiftUI.CoordinateSpace { .local }
}

public struct GlobalCoordinateSpace: CoordinateSpaceProtocol {
    public init() {}
    public var coordinateSpace: SwiftUI.CoordinateSpace { .global }
}

public struct NamedCoordinateSpace: CoordinateSpaceProtocol, Equatable {
    let name: AnyHashable
    public var coordinateSpace: SwiftUI.CoordinateSpace { .named(name) }
}

extension CoordinateSpaceProtocol where Self == LocalCoordinateSpace {
    public static var local: LocalCoordinateSpace { LocalCoordinateSpace() }
}
extension CoordinateSpaceProtocol where Self == GlobalCoordinateSpace {
    public static var global: GlobalCoordinateSpace { GlobalCoordinateSpace() }
}
extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    public static func named(_ name: some Hashable) -> NamedCoordinateSpace { NamedCoordinateSpace(name: AnyHashable(name)) }
}

extension GeometryProxy {
    public func frame(in coordinateSpace: some CoordinateSpaceProtocol) -> CGRect {
        frame(in: coordinateSpace.coordinateSpace)
    }
}

extension DragGesture {
    public init(minimumDistance: CGFloat = 10, coordinateSpace: some CoordinateSpaceProtocol = LocalCoordinateSpace()) {
        self.init(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace.coordinateSpace)
    }
}

extension View {
    public func onContinuousHover(coordinateSpace: some CoordinateSpaceProtocol = LocalCoordinateSpace(),
                                  perform action: @escaping (HoverPhase) -> Void) -> some View {
        onContinuousHover(coordinateSpace: coordinateSpace.coordinateSpace, perform: action)
    }
}

// MARK: Hover effects (iOS 18 CustomHoverEffect) -> hoverEffect(.automatic)

public protocol CustomHoverEffect {}

public struct AutomaticHoverEffect: CustomHoverEffect {
    public init() {}
}

extension CustomHoverEffect where Self == AutomaticHoverEffect {
    public static var automatic: AutomaticHoverEffect { AutomaticHoverEffect() }
}

struct ZRHoverEffectModifier: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if isEnabled { content.hoverEffect(.automatic) } else { content }
    }
}

extension View {
    // Every custom effect is shown as the automatic effect (iOS 16 has no custom hover effects).
    public func hoverEffect(_ effect: some CustomHoverEffect, isEnabled: Bool = true) -> some View {
        modifier(ZRHoverEffectModifier(isEnabled: isEnabled))
    }
}

// MARK: View modifiers

struct ZROnChangeModifier<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void
    func body(content: Content) -> some View {
        content
            .onAppear { if initial { action(value, value) } }
            // The capture list keeps the value of the render that installed this
            // closure, which iOS 14-16 call with the new value: (old, new).
            .onChange(of: value) { [value] newValue in action(value, newValue) }
    }
}

extension View {
    public func onChange<V: Equatable>(of value: V, initial: Bool = false,
                                       _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View {
        modifier(ZROnChangeModifier(value: value, initial: initial, action: action))
    }

    // iOS 16 scroll views always clip their content.
    public func scrollClipDisabled(_ disabled: Bool = true) -> some View { self }

    // iOS 18 gesture names are for debugging; disabling keeps subview gestures, as on iOS 18.
    public func gesture<T: Gesture>(_ gesture: T, name: String, isEnabled: Bool = true) -> some View {
        self.gesture(gesture, including: isEnabled ? .all : .subviews)
    }
}

extension Text {
    // iOS 16 Text accepts only a Color: Color and the hierarchical styles map
    // to colors; other styles (gradients, materials) leave the text unchanged.
    public func foregroundStyle<S: ShapeStyle>(_ style: S) -> Text {
        if let color = style as? Color { return foregroundColor(color) }
        if S.self == HierarchicalShapeStyle.self,
           let level = Mirror(reflecting: style).children.first(where: { $0.label == "id" })?.value as? UInt32 {
            switch level {
            case 0: return foregroundColor(.primary)
            case 1: return foregroundColor(.secondary)
            case 2: return foregroundColor(Color(uiColor: .tertiaryLabel))
            default: return foregroundColor(Color(uiColor: .quaternaryLabel))
            }
        }
        return self
    }
}

// MARK: Protocol requirements added in iOS 17/18 (iOS 16 SwiftUI never calls them)

public enum LayoutDirectionBehavior: Hashable, Sendable {
    case fixed
    case mirrors(in: LayoutDirection)
    public static var mirrors: LayoutDirectionBehavior { .mirrors(in: .rightToLeft) }
}

extension Shape {
    public var layoutDirectionBehavior: LayoutDirectionBehavior { .mirrors }
}

extension UIViewRepresentable {
    public static func _layoutOptions(_ provider: UIViewType) -> _PlatformViewRepresentableLayoutOptions {
        _PlatformViewRepresentableLayoutOptions(rawValue: 0)
    }
}

// MARK: StrokeShapeView (iOS 17)

public struct StrokeShapeView<Content: Shape, Style: ShapeStyle, Background: View>: View {
    public var shape: Content
    public var style: Style
    public var strokeStyle: StrokeStyle
    public var isAntialiased: Bool
    public var background: Background

    public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        self.shape = shape; self.style = style; self.strokeStyle = strokeStyle
        self.isAntialiased = isAntialiased; self.background = background
    }

    public var body: some View {
        background.overlay(shape.stroke(style, style: strokeStyle))
    }
}

// MARK: LazyState (iOS 18 SPI made public in the iOS 27 SDK)

// A @State whose initial value is computed on first use. iOS 16 SwiftUI
// installs the nested State properties; the lazily computed initial value is
// cached in a reference box held by one of them, so it is computed once per
// view identity, and writes go to the other State so the view updates.
final class ZRLazyBox<Value> {
    var value: Value?
}

@propertyWrapper
public struct LazyState<Value>: DynamicProperty {
    public enum Storage {
        case thunk(() -> Value)
        case value(Value)
    }

    var _storage: Storage
    @State var _box = ZRLazyBox<Value>()
    @State var _written: Value? = nil

    public init(wrappedValue: @autoclosure @escaping () -> Value) {
        _storage = .thunk(wrappedValue)
    }

    func initial() -> Value {
        if let v = _box.value { return v }
        let v: Value
        switch _storage {
        case .thunk(let make): v = make()
        case .value(let value): v = value
        }
        _box.value = v
        return v
    }

    public var wrappedValue: Value {
        get { _written ?? initial() }
        nonmutating set { _written = newValue }
    }

    public var projectedValue: Binding<Value> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
    }
}

// MARK: Bindable (iOS 17)

// Bindings to the mutable properties of an observable reference. Changes are
// written through the key path to the object.
@propertyWrapper @dynamicMemberLookup
public struct Bindable<Value> {
    public var wrappedValue: Value
    public var projectedValue: Bindable<Value> { self }
    public init(projectedValue: Bindable<Value>) { self = projectedValue }
}

extension Bindable where Value: AnyObject, Value: ZRObservation.Observable {
    public init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    public init(_ wrappedValue: Value) { self.wrappedValue = wrappedValue }
}

extension Bindable where Value: AnyObject {
    public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<Value, Subject>) -> Binding<Subject> {
        let object = wrappedValue
        return Binding(get: { object[keyPath: keyPath] }, set: { object[keyPath: keyPath] = $0 })
    }
}
