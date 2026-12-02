// AsyncIteratorProtocol.next(isolation:) (Swift 6 / iOS 18) for iOS 16.
//
// Exported as the dispatch thunk `$sScI4next9isolation...FTj` (and its async
// function pointer). Callers of that thunk pass, in order: the indirect result,
// the isolation actor, `self` (context register), a pointer to an indirect
// buffer for the typed error, the Self metadata and the witness table. This
// extension method has exactly that lowering because the error buffer is its
// last explicit argument. It calls the iOS 16 requirement next(), as the
// iOS 18 default implementation does.
//
// Errors: the thrown error is stored into the caller's buffer as `any Error`,
// and a shared flag error is thrown so the caller sees a non-null error
// indicator (it reads the error from the buffer, not from the indicator).
// This is exact when the iterator's Failure is `any Error` (all throwing
// iterators of the iOS 16 SDK and untyped-throws iterators) or Never (nothing
// is thrown). Iterators with a concrete typed Failure are not supported.
import Swift

final class ZRTypedErrorFlag: Error, @unchecked Sendable {
    static let shared = ZRTypedErrorFlag()
}

extension AsyncIteratorProtocol {
    public mutating func _zrNext(isolation actor: isolated (any Actor)?,
                                 _ errorBuffer: UnsafeMutableRawPointer?) async throws -> Element? {
        do {
            return try await next()
        } catch {
            errorBuffer?.initializeMemory(as: (any Error).self, to: error)
            throw ZRTypedErrorFlag.shared
        }
    }
}
