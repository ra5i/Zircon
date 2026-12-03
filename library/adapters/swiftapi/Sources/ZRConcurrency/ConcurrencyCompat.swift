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
