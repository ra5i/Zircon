// Observable objects in the environment (iOS 17): @Environment(Model.self)
// and .environment(model), on iOS 16's environment system. Objects are stored
// in one EnvironmentValues slot keyed by their type and read through a key
// path with a generic subscript, so ordinary Environment<Value>(keyPath)
// propagation applies.
import SwiftUI
import ZRObservation

public struct ZRObservableTypeKey<T: AnyObject>: Hashable {
    public init() {}
    public static func == (a: Self, b: Self) -> Bool { true }
    public func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(T.self)) }
}

// The objects plus the observation generation when they were injected: a
// later injection after any observable change is a different value, so the
// views reading it are invalidated.
struct ZRObservableObjects {
    var objects: [ObjectIdentifier: AnyObject] = [:]
    var generation = 0
}
struct ZRObservableObjectsKey: EnvironmentKey {
    static let defaultValue = ZRObservableObjects()
}

extension EnvironmentValues {
    var _zrObservables: [ObjectIdentifier: AnyObject] {
        get { self[ZRObservableObjectsKey.self].objects }
        set { self[ZRObservableObjectsKey.self] = ZRObservableObjects(objects: newValue, generation: ZRObservationPump.shared.generation) }
    }
    public subscript<T: AnyObject>(zrObservable key: ZRObservableTypeKey<T>) -> T? {
        get { _zrObservables[ObjectIdentifier(T.self)] as? T }
        set { _zrObservables[ObjectIdentifier(T.self)] = newValue }
    }
    public subscript<T: AnyObject>(zrObservableRequired key: ZRObservableTypeKey<T>) -> T {
        guard let o = _zrObservables[ObjectIdentifier(T.self)] as? T else {
            fatalError("No Observable object of type \(T.self) found. A View.environmentObject(_:) for \(T.self) may be missing as an ancestor of this view.")
        }
        return o
    }
}

extension Environment {
    public init<T: AnyObject & ZRObservation.Observable>(_ objectType: T.Type) where Value == T? {
        self.init(\EnvironmentValues.[zrObservable: ZRObservableTypeKey<T>()])
    }
    public init(_ objectType: Value.Type) where Value: AnyObject, Value: ZRObservation.Observable {
        self.init(\EnvironmentValues.[zrObservableRequired: ZRObservableTypeKey<Value>()])
    }
}

extension View {
    public nonisolated func environment<T: AnyObject & ZRObservation.Observable>(_ object: T?) -> some View {
        environment(\EnvironmentValues.[zrObservable: ZRObservableTypeKey<T>()], object)
    }
}
