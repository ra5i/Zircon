// Swift fixture for the runtime-compat test: an opaque return type, a native
// Swift class instance and an Error type, all reachable from C by symbol name.
public func zmake() -> some Hashable { 42 }

public final class ZBox { public init() {} }

@_cdecl("ztest_new_box")
public func ztestNewBox() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(ZBox()).toOpaque()
}

public enum ZError: Error { case boom }
