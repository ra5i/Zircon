// Discarding task groups (Swift 5.9 / iOS 17) on iOS 16 task groups.
//
// DiscardingTaskGroup and ThrowingDiscardingTaskGroup are @frozen structs
// holding one task-group pointer, like TaskGroup<Void>. withDiscardingTaskGroup
// runs the body with an iOS 16 Void task group seen as a discarding group,
// then waits for (and drops the results of) every remaining child, which is
// what the iOS 17 version guarantees. Difference: finished children's Void
// results are released when the group is drained, not as each child ends.

@_silgen_name("swift_taskGroup_cancelAll") func _zrTaskGroupCancelAll(_ group: UnsafeRawPointer)
@_silgen_name("swift_taskGroup_isEmpty") func _zrTaskGroupIsEmpty(_ group: UnsafeRawPointer) -> Bool
@_silgen_name("swift_taskGroup_isCancelled") func _zrTaskGroupIsCancelled(_ group: UnsafeRawPointer) -> Bool

@frozen public struct DiscardingTaskGroup {
    @usableFromInline let _group: UnsafeRawPointer
    public var isEmpty: Bool { _zrTaskGroupIsEmpty(_group) }
    public func cancelAll() { _zrTaskGroupCancelAll(_group) }
    public var isCancelled: Bool { _zrTaskGroupIsCancelled(_group) }
}

@frozen public struct ThrowingDiscardingTaskGroup<Failure: Error> {
    @usableFromInline let _group: UnsafeRawPointer
    public var isEmpty: Bool { _zrTaskGroupIsEmpty(_group) }
    public func cancelAll() { _zrTaskGroupCancelAll(_group) }
    public var isCancelled: Bool { _zrTaskGroupIsCancelled(_group) }
}

public func withDiscardingTaskGroup<GroupResult>(returning returnType: GroupResult.Type = GroupResult.self,
                                                 isolation: isolated (any Actor)?,
                                                 body: (inout DiscardingTaskGroup) async -> GroupResult) async -> GroupResult {
    await _zrWithTaskGroup16(of: Void.self, returning: GroupResult.self) { group in
        var discarding = unsafeBitCast(group, to: DiscardingTaskGroup.self)
        let result = await body(&discarding)
        await group.waitForAll()
        return result
    }
}

public func withThrowingDiscardingTaskGroup<GroupResult>(returning returnType: GroupResult.Type = GroupResult.self,
                                                         isolation: isolated (any Actor)?,
                                                         body: (inout ThrowingDiscardingTaskGroup<Error>) async throws -> GroupResult) async throws -> GroupResult {
    try await _zrWithThrowingTaskGroup16(of: Void.self, returning: GroupResult.self) { group in
        var discarding = unsafeBitCast(group, to: ThrowingDiscardingTaskGroup<Error>.self)
        let result: GroupResult
        do {
            result = try await body(&discarding)
        } catch {
            group.cancelAll()
            while (try? await group.next()) != nil {}
            throw error
        }
        try await group.waitForAll()
        return result
    }
}
