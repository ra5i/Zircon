// Synchronization.Mutex / _Cell / _MutexHandle (iOS 18) type metadata for iOS 16.
// Apps inline every Mutex operation (@_alwaysEmitIntoClient / @_transparent in
// the SDK), so only the types' metadata is needed. The declarations below copy
// the SDK's stored layout exactly: Mutex = _MutexHandle (a _Cell holding an
// os_unfair_lock) followed by _Cell<Value>; _Cell has the raw layout of Value.
import Builtin
import Darwin

@frozen @_rawLayout(like: Value)
public struct _Cell<Value: ~Copyable>: ~Copyable {
    @usableFromInline var _rawAddress: Builtin.RawPointer { Builtin.addressOfRawLayout(self) }
    public var _address: UnsafeMutablePointer<Value> { UnsafeMutablePointer<Value>(_rawAddress) }
    public init(_ initialValue: consuming Value) { _address.initialize(to: initialValue) }
    deinit { _address.deinitialize(count: 1) }
}

@frozen @_staticExclusiveOnly
public struct _MutexHandle: ~Copyable {
    @usableFromInline let value: _Cell<os_unfair_lock>
    public init() { value = _Cell(os_unfair_lock()) }
}

@frozen @_staticExclusiveOnly
public struct Mutex<Value: ~Copyable>: ~Copyable {
    @usableFromInline let handle: _MutexHandle = _MutexHandle()
    @usableFromInline let value: _Cell<Value>
    public init(_ initialValue: consuming sending Value) { value = _Cell(initialValue) }
}

extension Mutex: @unchecked Sendable where Value: ~Copyable {}
