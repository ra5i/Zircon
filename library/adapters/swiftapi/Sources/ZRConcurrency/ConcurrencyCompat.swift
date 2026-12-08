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
// The iOS 18 default implementation, `(extension in Swift):AsyncIteratorProtocol.next(isolation:)`
// (`$sScIsE4next9isolation...F`, called directly by witness thunks of iterators that do not implement
// next(isolation:) themselves), is the same function reached through a trampoline that aliases.py
// generates: a generic function with an indirect typed error takes the Self metadata and witness
// table before the error buffer (x3, x4, x5 = metadata, table, buffer), where this method takes
// them after it (x3, x4, x5 = buffer, metadata, table).
//
// Errors: the thrown error is stored into the caller's buffer as the iterator's
// Failure type (`error as! Failure`, as the iOS 18 default implementation
// does), and a shared flag error is thrown so the caller sees a non-null error
// indicator (it reads the error from the buffer, not from the indicator).
// Failure comes from ZirconSwiftRuntimeCompat (zircon_iteratorFailure, which
// the iOS 16 runtime cannot answer itself). Without that framework the error
// is stored as `any Error`, which is exact only when Failure is `any Error` or
// Never.
import Swift
import Darwin

final class ZRTypedErrorFlag: Error, @unchecked Sendable {
    static let shared = ZRTypedErrorFlag()
}

private typealias ZRFailureOf = @convention(c) (UnsafeRawPointer) -> UnsafeRawPointer?
private let zrIteratorFailure: ZRFailureOf? = {
    guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "zircon_iteratorFailure") else { return nil }  // RTLD_DEFAULT
    return unsafeBitCast(p, to: ZRFailureOf.self)
}()

private func zrStoreFailure(_ error: any Error, iterator: Any.Type, into buffer: UnsafeMutableRawPointer) {
    guard let resolve = zrIteratorFailure,
          let failure = resolve(unsafeBitCast(iterator, to: UnsafeRawPointer.self)) else {
        buffer.initializeMemory(as: (any Error).self, to: error)
        return
    }
    func store<F>(_: F.Type) {
        guard let typed = error as? F else {
            fatalError("Zircon: \(iterator).next() threw \(type(of: error)), which is not its Failure type \(F.self)")
        }
        buffer.initializeMemory(as: F.self, to: typed)
    }
    _openExistential(unsafeBitCast(failure, to: Any.Type.self), do: store)
}

extension AsyncIteratorProtocol {
    public mutating func _zrNext(isolation actor: isolated (any Actor)?,
                                 _ errorBuffer: UnsafeMutableRawPointer?) async throws -> Element? {
        do {
            return try await next()
        } catch {
            if let errorBuffer { zrStoreFailure(error, iterator: Self.self, into: errorBuffer) }
            throw ZRTypedErrorFlag.shared
        }
    }

}

// MARK: Swift 6 `isolation:` entry points of the iOS 16 concurrency library.
// Each one runs on the isolation actor it is given (the `isolated` parameter)
// and calls the iOS 16 entry point, which the iOS 18 versions supersede with
// the same results.

extension TaskGroup {
    public mutating func next(isolation actor: isolated (any Actor)?) async -> ChildTaskResult? {
        await next()
    }
}

extension TaskGroup.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async -> ChildTaskResult? {
        await next()
    }
}

extension AsyncStream.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async -> Element? {
        await next()
    }
}

extension ThrowingTaskGroup {
    public mutating func next(isolation actor: isolated (any Actor)?) async throws -> ChildTaskResult? {
        try await next()
    }
}

extension ThrowingTaskGroup.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async throws(Failure) -> ChildTaskResult? {
        do { return try await next() } catch { throw error as! Failure }
    }
}

extension AsyncThrowingStream.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do { return try await next() } catch { throw error as! Failure }
    }
}

@_silgen_name("$ss13withTaskGroup2of9returning4bodyq_xm_q_mq_ScGyxGzYaXEtYar0_lF")
func _zrWithTaskGroup16<ChildTaskResult, GroupResult>(
    of: ChildTaskResult.Type, returning: GroupResult.Type,
    body: (inout TaskGroup<ChildTaskResult>) async -> GroupResult) async -> GroupResult

@_silgen_name("$ss21withThrowingTaskGroup2of9returning4bodyq_xm_q_mq_Scgyxs5Error_pGzYaKXEtYaKr0_lF")
func _zrWithThrowingTaskGroup16<ChildTaskResult, GroupResult>(
    of: ChildTaskResult.Type, returning: GroupResult.Type,
    body: (inout ThrowingTaskGroup<ChildTaskResult, Error>) async throws -> GroupResult) async throws -> GroupResult

public func withTaskGroup<ChildTaskResult: Sendable, GroupResult>(
    of childTaskResultType: ChildTaskResult.Type, returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout TaskGroup<ChildTaskResult>) async -> GroupResult) async -> GroupResult {
    await _zrWithTaskGroup16(of: childTaskResultType, returning: returnType, body: body)
}

public func withThrowingTaskGroup<ChildTaskResult: Sendable, GroupResult>(
    of childTaskResultType: ChildTaskResult.Type, returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout ThrowingTaskGroup<ChildTaskResult, Error>) async throws -> GroupResult) async throws -> GroupResult {
    try await _zrWithThrowingTaskGroup16(of: childTaskResultType, returning: returnType, body: body)
}

// Task-local binding, as the standard library implements withValue: push the
// value under this TaskLocal's key, run the operation, pop.
@_silgen_name("swift_task_localValuePush")
func _zrTaskLocalValuePush<Value>(key: UnsafeRawPointer, value: __owned Value)
@_silgen_name("swift_task_localValuePop")
func _zrTaskLocalValuePop()

extension TaskLocal {
    public func withValue<R>(_ valueDuringOperation: Value, operation: () async throws -> R,
                             isolation: isolated (any Actor)?, file: String, line: UInt) async throws -> R {
        _zrTaskLocalValuePush(key: UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()), value: valueDuringOperation)
        defer { _zrTaskLocalValuePop() }
        return try await operation()
    }
}

extension AsyncStream {
    public static func makeStream(of elementType: Element.Type = Element.self,
                                  bufferingPolicy limit: Continuation.BufferingPolicy = .unbounded)
        -> (stream: AsyncStream<Element>, continuation: AsyncStream<Element>.Continuation) {
        var continuation: AsyncStream<Element>.Continuation!
        let stream = AsyncStream<Element>(bufferingPolicy: limit) { continuation = $0 }
        return (stream: stream, continuation: continuation!)
    }
}

extension SerialExecutor {
    // Default witness of a requirement the iOS 16 runtime never calls.
    public func isSameExclusiveExecutionContext(other: Self) -> Bool { false }
}

extension AsyncThrowingStream where Failure == Error {
    public static func makeStream(of elementType: Element.Type = Element.self, throwing failureType: (any Error).Type = (any Error).self,
                                  bufferingPolicy limit: Continuation.BufferingPolicy = .unbounded)
        -> (stream: AsyncThrowingStream<Element, Failure>, continuation: AsyncThrowingStream<Element, Failure>.Continuation) {
        var continuation: AsyncThrowingStream<Element, Failure>.Continuation!
        let stream = AsyncThrowingStream<Element, Failure>(bufferingPolicy: limit) { continuation = $0 }
        return (stream: stream, continuation: continuation!)
    }
}

// Task.startOnMainActor (Swift 6 runtime SPI used by @MainActor Task closures):
// a main-actor task; the first part is not run synchronously on iOS 16.
extension Task where Failure == Error {
    @discardableResult
    public static func startOnMainActor(priority: TaskPriority? = nil,
                                        _ work: __owned @Sendable @escaping @MainActor () async throws -> Success) -> Task<Success, Error> {
        Task(priority: priority) { @MainActor in try await work() }
    }
}
extension Task where Failure == Never {
    @discardableResult
    public static func startOnMainActor(priority: TaskPriority? = nil,
                                        _ work: __owned @Sendable @escaping @MainActor () async -> Success) -> Task<Success, Never> {
        Task(priority: priority) { @MainActor in await work() }
    }
}
