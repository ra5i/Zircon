// Swift fixture for the runtime-compat test: an opaque return type, a native
// Swift class instance and an Error type, all reachable from C by symbol name.
public func zmake() -> some Hashable { 42 }

public final class ZBox { public init() {} }

@_cdecl("ztest_new_box")
public func ztestNewBox() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(ZBox()).toOpaque()
}

public enum ZError: Error { case boom }

// Array fixtures for the pre-specialization thunks: storage the test can
// pass in x20 (self) and inspect afterwards.
public final class ZElem {}
public var zca0 = ContiguousArray<AnyObject>()
public var zca1 = ContiguousArray<AnyObject>()
@_cdecl("ztest_ca_reset") public func ztestCAReset(_ n: Int) {
    let objs = (0..<n).map { _ in ZElem() as AnyObject }
    zca0 = []; zca0.append(contentsOf: objs)          // two independent buffers
    zca1 = []; zca1.append(contentsOf: objs)
}
public var zshare0 = ContiguousArray<AnyObject>(), zshare1 = ContiguousArray<AnyObject>()
@_cdecl("ztest_ca_share") public func ztestCAShare() { zshare0 = zca0; zshare1 = zca1 }   // make both non-unique
// Address of the global itself (globals have stable storage).
@_cdecl("ztest_ca_ptr") public func ztestCAPtr(_ i: Int) -> UnsafeMutableRawPointer {
    i == 0 ? UnsafeMutableRawPointer(&zca0) : UnsafeMutableRawPointer(&zca1)
}
@_cdecl("ztest_ca_count") public func ztestCACount(_ i: Int) -> Int { i == 0 ? zca0.count : zca1.count }
@_cdecl("ztest_ca_capacity") public func ztestCACapacity(_ i: Int) -> Int { i == 0 ? zca0.capacity : zca1.capacity }
@_cdecl("ztest_ca_same") public func ztestCASame() -> Bool {
    zca0.count == zca1.count && zip(zca0, zca1).allSatisfy { $0 === $1 }
}
@_cdecl("ztest_new_elem") public func ztestNewElem() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(ZElem()).toOpaque()
}
