// Synchronization.Mutex / _Cell / _MutexHandle (iOS 18) type metadata for iOS 16.
//
// Apps inline every Mutex operation (@_alwaysEmitIntoClient / @_transparent in
// the SDK), so only the types' metadata is needed: their layout and value
// witnesses. The SDK declares them with noncopyable generics (~Copyable) and
// @_rawLayout; that puts Swift 6 inverted-protocol information into the type
// descriptors, which the iOS 16 runtime cannot instantiate from a mangled name
// (it returns NULL). They are declared here as ordinary generic structs with
// the same layout:
//   _Cell<V>      one stored V: same size, stride and alignment as
//                 @_rawLayout(like: V); destroying it destroys the value, as
//                 the SDK _Cell's deinit does;
//   _MutexHandle  a _Cell<os_unfair_lock> (4 bytes);
//   Mutex<V>      handle followed by _Cell<V>.
// Apps never copy these values (the SDK types are noncopyable at compile time).
import Darwin

@frozen public struct _Cell<Value> {
    @usableFromInline var _value: Value
    public init(_ initialValue: Value) { _value = initialValue }
}

@frozen public struct _MutexHandle {
    @usableFromInline let value: _Cell<os_unfair_lock>
    public init() { value = _Cell(os_unfair_lock()) }
}

@frozen public struct Mutex<Value> {
    @usableFromInline let handle: _MutexHandle = _MutexHandle()
    @usableFromInline let value: _Cell<Value>
    public init(_ initialValue: Value) { value = _Cell(initialValue) }
}

extension Mutex: @unchecked Sendable {}
