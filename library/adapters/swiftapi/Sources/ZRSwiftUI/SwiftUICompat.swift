// SwiftUI APIs from iOS 17/18 implemented with iOS 16 SwiftUI.
// Built as module ZRSwiftUI; build.sh exports every public symbol under the
// SwiftUI name it stands for (module name replaced in the demangled form).
import SwiftUI
import Foundation
import UIKit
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
        // HoverEffect.automatic names iOS 16's own hoverEffect(_:); a bare .automatic would resolve to
        // this module's CustomHoverEffect overload and nest this modifier forever (stack overflow).
        if isEnabled { content.hoverEffect(HoverEffect.automatic) } else { content }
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

// Same stored layout as the SDK's @frozen type (apps build it inline).
@frozen public struct StrokeShapeView<Content: Shape, Style: ShapeStyle, Background: View>: View {
    @usableFromInline var view: ModifiedContent<SwiftUI._ShapeView<_StrokedShape<Content>, Style>, _BackgroundModifier<Background>>
    public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        view = ModifiedContent(content: SwiftUI._ShapeView(shape: _StrokedShape(shape: shape, style: strokeStyle),
                                                         style: style, fillStyle: FillStyle(antialiased: isAntialiased)),
                               modifier: _BackgroundModifier(background: background))
    }
    public var shape: Content { view.content.shape.shape }
    public var body: some View { view }
}

// MARK: LazyState (iOS 18 SPI made public in the iOS 27 SDK)

// Apps' inlined code requires LazyState<Value> to be laid out as
// (Storage, AnyObject?). That is exactly State<Storage>'s layout
// (@frozen: `_value: Storage`, `_location: AnyLocation<Storage>?`), so SwiftUI
// manages this field as a State<Storage>: _makeProperty is State's, which
// keeps the value in the view graph and invalidates the view when it changes.
// Reads and writes go through State<Storage>'s public wrappedValue on the
// same memory. The initial-value thunk runs on first read; its result is
// stored as .value.
@propertyWrapper
public struct LazyState<Value>: DynamicProperty {
    public enum Storage {
        case thunk(() -> Value)
        case value(Value)
    }

    var _storage: Storage
    var _location: AnyObject?

    public init(wrappedValue: @autoclosure @escaping () -> Value) {
        _storage = .thunk(wrappedValue)
        _location = nil
    }

    var _state: State<Storage> { unsafeBitCast(self, to: State<Storage>.self) }

    public var wrappedValue: Value {
        get {
            if let location = _location { ZRObservationPump.shared.register(location, Self.self) }
            switch _state.wrappedValue {
            case .value(let v): return v
            case .thunk(let make):
                let v = make()
                _state.wrappedValue = .value(v)
                return v
            }
        }
        nonmutating set { _state.wrappedValue = .value(newValue) }
    }

    public var projectedValue: Binding<Value> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
    }

    public static func _makeProperty<V>(in buffer: inout _DynamicPropertyBuffer, container: _GraphValue<V>,
                                        fieldOffset: Int, inputs: inout _GraphInputs) {
        State<Storage>._makeProperty(in: &buffer, container: container, fieldOffset: fieldOffset, inputs: &inputs)
    }
}

// MARK: Observation -> SwiftUI invalidation (iOS 16)

// iOS 17 SwiftUI re-renders views whose body read an observable property that
// later changes; iOS 16 SwiftUI does not. Here every change to any observable
// model schedules (once per main-queue turn) a refresh that
//  * re-assigns the current value of each live LazyState: SwiftUI then
//    re-renders the views owning those models (their bodies read the models
//    again and pass new values down), and
//  * advances a version stored with environment-injected observables, so
//    views reading @Environment(Model.self) are invalidated when the
//    injecting view re-renders.
// Views that only hold a model passed in as a plain property re-render when
// their parent does.
final class ZRObservationPump: @unchecked Sendable {
    static let shared: ZRObservationPump = {
        let p = ZRObservationPump()
        zrObservationWillMutate = { p.schedule() }
        zrObservationDidAccess = { ZRGraphInvalidator.noteCurrentGraph() }
        return p
    }()
    private let lock = NSLock()
    private var refreshers: [ObjectIdentifier: (weak: Weak, refresh: (AnyObject) -> Void)] = [:]
    private var scheduled = false
    private(set) var generation = 0

    final class Weak { weak var object: AnyObject?; init(_ o: AnyObject) { object = o } }

    func register<V>(_ location: AnyObject, _ type: LazyState<V>.Type) {
        let id = ObjectIdentifier(location)
        lock.lock(); defer { lock.unlock() }
        if refreshers[id] != nil { return }
        refreshers[id] = (Weak(location), { loc in
            // A LazyState sharing this location: its State<Storage> view reads
            // the current value from the location and writes it back.
            var probe = LazyState<V>(wrappedValue: zrUnavailable("LazyState refresh"))
            probe._location = loc
            // Re-storing the same bits is not a change for SwiftUI; store the
            // current value as a thunk (a different case) so the owning view
            // is invalidated. Its next read turns it back into .value.
            let state = probe._state
            switch state.wrappedValue {
            case .value(let v): state.wrappedValue = .thunk({ v })
            case .thunk(let make): state.wrappedValue = .thunk(make)
            }
        })
    }

    func schedule() {
        lock.lock()
        let first = !scheduled
        scheduled = true
        lock.unlock()
        if first { DispatchQueue.main.async { self.refresh() } }
    }

    private func refresh() {
        lock.lock()
        scheduled = false
        generation &+= 1
        var live: [(AnyObject, (AnyObject) -> Void)] = []
        for (id, entry) in refreshers {
            if let o = entry.weak.object { live.append((o, entry.refresh)) } else { refreshers[id] = nil }
        }
        lock.unlock()
        for (o, refresh) in live { refresh(o) }
        ZRGraphInvalidator.invalidateAll()
    }
}

// Installed at load (see C/swiftui_init.c) so observation works in apps that
// never use LazyState.
@_cdecl("zr_swiftui_install_observation")
public func zr_swiftui_install_observation() { _ = ZRObservationPump.shared }

// Views whose model is held in a plain @State (or anywhere SwiftUI cannot see)
// are not invalidated by the per-location refresh above. As a fallback, every
// view graph that evaluated a body reading an observable is fully
// invalidated (AttributeGraph AGGraphInvalidateAllValues) and its hosting
// views are asked to update: all bodies re-run and read current model values.
// The graph is found from inside the body evaluation (AGSubgraphGetCurrent).
enum ZRGraphInvalidator {
    typealias GetCurrent = @convention(c) () -> UnsafeMutableRawPointer?
    typealias GetGraph = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
    typealias GraphFn = @convention(c) (UnsafeMutableRawPointer) -> Void
    static let handle = dlopen("/System/Library/PrivateFrameworks/AttributeGraph.framework/AttributeGraph", RTLD_NOLOAD | RTLD_LAZY)
    static func sym<T>(_ n: String, _ t: T.Type) -> T? { handle.flatMap { dlsym($0, n) }.map { unsafeBitCast($0, to: t) } }
    static let getCurrent = sym("AGSubgraphGetCurrent", GetCurrent.self)
    static let getGraph = sym("AGSubgraphGetGraph", GetGraph.self)
    static let invalidateAllValues = sym("AGGraphInvalidateAllValues", GraphFn.self)
    static let setNeedsUpdate = sym("AGGraphSetNeedsUpdate", GraphFn.self)
    static let lock = NSLock()
    nonisolated(unsafe) static var graphs: Set<UnsafeMutableRawPointer> = []

    static func noteCurrentGraph() {
        guard Thread.isMainThread, let gc = getCurrent, let gg = getGraph,
              let sub = gc(), let g = gg(sub) else { return }
        lock.lock(); defer { lock.unlock() }
        if graphs.insert(g).inserted { _ = Unmanaged<CFTypeRef>.fromOpaque(g).retain() }
    }

    static func invalidateAll() {
        lock.lock(); let gs = graphs; lock.unlock()
        guard !gs.isEmpty, let inv = invalidateAllValues else { return }
        for g in gs { inv(g); setNeedsUpdate?(g) }
        for scene in UIApplication.shared.connectedScenes {
            for w in (scene as? UIWindowScene)?.windows ?? [] { markHosts(w) }
        }
    }

    static func markHosts(_ v: UIView) {
        if NSStringFromClass(type(of: v)).contains("HostingView") { v.setNeedsLayout(); v.setNeedsDisplay() }
        for s in v.subviews { markHosts(s) }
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
