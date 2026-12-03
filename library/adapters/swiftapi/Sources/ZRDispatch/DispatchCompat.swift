// Dispatch Swift APIs from iOS 17 for iOS 16: DispatchSerialQueue's
// attributes and initializer. iOS 16 serial queues are the same
// OS_dispatch_queue_serial objects, created with DispatchQueue(label:...).
import Dispatch
import Foundation

// DispatchSerialQueue.Attributes; aliases.py exports it under the nested name.
public struct ZRSerialQueueAttributes: OptionSet, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
    public static let initiallyInactive = ZRSerialQueueAttributes(rawValue: 1 << 2)
}

extension NSObject {
    // DispatchSerialQueue.init(label:qos:attributes:autoreleaseFrequency:target:).
    // An allocating initializer of an Objective-C class extension and a static
    // method have the same calling convention (arguments, then the class in the
    // context register; an owned object returned), so this factory can return
    // the queue libdispatch creates.
    @_silgen_name("$sSo24OS_dispatch_queue_serialC8DispatchE5label3qos10attributes20autoreleaseFrequency6targetABSS_AC0E3QoSVAbCE10AttributesVSo0a1_b1_C0CACE011AutoreleaseJ0OANSgtcfC")
    public static func _zrSerialQueue(label: String, qos: DispatchQoS, attributes: ZRSerialQueueAttributes,
                                      autoreleaseFrequency: DispatchQueue.AutoreleaseFrequency, target: DispatchQueue?) -> AnyObject {
        var attrs: DispatchQueue.Attributes = []
        if attributes.contains(.initiallyInactive) { attrs.insert(.initiallyInactive) }
        return DispatchQueue(label: label, qos: qos, attributes: attrs, autoreleaseFrequency: autoreleaseFrequency, target: target)
    }
}

// DispatchSerialQueue as an actor executor (iOS 17). iOS 16 dispatch queues
// are not executors: each queue gets one executor object (kept alive by the
// queue) that runs actor jobs on that queue, so actor isolation stays serial
// on the queue the app chose.
final class ZRQueueExecutor: SerialExecutor, @unchecked Sendable {
    let queue: DispatchQueue
    init(queue: DispatchQueue) { self.queue = queue }
    func enqueue(_ job: UnownedJob) {
        let executor = asUnownedSerialExecutor()
        queue.async { job._runSynchronously(on: executor) }
    }
    func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }
}

private var zrExecutorKey: UInt8 = 0

extension NSObject {
    // OS_dispatch_queue_serial_executor.asUnownedSerialExecutor(); self is the queue.
    @_silgen_name("$sSo33OS_dispatch_queue_serial_executorC8DispatchE23asUnownedSerialExecutorSceyF")
    public func _zrQueueAsUnownedSerialExecutor() -> UnownedSerialExecutor {
        objc_sync_enter(self); defer { objc_sync_exit(self) }
        if let e = objc_getAssociatedObject(self, &zrExecutorKey) as? ZRQueueExecutor {
            return e.asUnownedSerialExecutor()
        }
        let e = ZRQueueExecutor(queue: unsafeBitCast(self, to: DispatchQueue.self))
        objc_setAssociatedObject(self, &zrExecutorKey, e, .OBJC_ASSOCIATION_RETAIN)
        return e.asUnownedSerialExecutor()
    }
}
