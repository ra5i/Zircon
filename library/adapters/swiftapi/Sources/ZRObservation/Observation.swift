// Observation (iOS 17) for iOS 16: Observable, ObservationRegistrar and
// withObservationTracking, with the semantics of the Swift open-source
// implementation: access() inside withObservationTracking records the
// key path; the first willSet of a recorded key path calls onChange once and
// cancels the tracking.
//
// Difference: iOS 16 SwiftUI does not itself track @Observable models, so a
// view reading an @Observable model directly is not invalidated by this
// library alone.
import Foundation

public protocol Observable {}

// Called (on any thread) after an observable property is about to change.
// ZirconSwiftAPICompat's SwiftUI layer installs a handler that invalidates the
// SwiftUI views holding observable models (iOS 16 SwiftUI does not track
// Observation itself).
public nonisolated(unsafe) var zrObservationWillMutate: (() -> Void)?
// Called on every observable read (SwiftUI layer: notes the view graph being updated).
public nonisolated(unsafe) var zrObservationDidAccess: (() -> Void)?

final class ZRObservationContext: @unchecked Sendable {
    private let lock = NSLock()
    private var nextID = 0
    private var observers: [Int: (Set<AnyKeyPath>, @Sendable () -> Void)] = [:]

    func register(_ keyPaths: Set<AnyKeyPath>, _ onChange: @escaping @Sendable () -> Void) -> Int {
        lock.lock(); defer { lock.unlock() }
        nextID += 1
        observers[nextID] = (keyPaths, onChange)
        return nextID
    }
    func cancel(_ id: Int) { lock.lock(); observers[id] = nil; lock.unlock() }
    func willSet(_ keyPath: AnyKeyPath) {
        lock.lock()
        var fire: [@Sendable () -> Void] = []
        for (id, (paths, action)) in observers where paths.contains(keyPath) {
            fire.append(action); observers[id] = nil
        }
        lock.unlock()
        for f in fire { f() }
    }
}

// Accesses recorded on this thread while withObservationTracking runs.
final class ZRAccessList {
    var entries: [ObjectIdentifier: (ZRObservationContext, Set<AnyKeyPath>)] = [:]
    func add(_ context: ZRObservationContext, _ keyPath: AnyKeyPath) {
        let id = ObjectIdentifier(context)
        if entries[id] == nil { entries[id] = (context, []) }
        entries[id]!.1.insert(keyPath)
    }
}

private let zrTrackingKey: pthread_key_t = { var k = pthread_key_t(); pthread_key_create(&k, nil); return k }()
private var zrCurrentAccessList: ZRAccessList? {
    get { pthread_getspecific(zrTrackingKey).map { Unmanaged<ZRAccessList>.fromOpaque($0).takeUnretainedValue() } }
}

public struct ObservationRegistrar: Sendable {
    let context = ZRObservationContext()

    public init() {}

    public func access<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {
        zrCurrentAccessList?.add(context, keyPath)
        zrObservationDidAccess?()
    }

    public func willSet<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {
        context.willSet(keyPath)
        zrObservationWillMutate?()
    }

    public func didSet<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {}

    public func withMutation<Subject: Observable, Member, T>(of subject: Subject, keyPath: KeyPath<Subject, Member>,
                                                             _ mutation: () throws -> T) rethrows -> T {
        willSet(subject, keyPath: keyPath)
        defer { didSet(subject, keyPath: keyPath) }
        return try mutation()
    }
}

public func withObservationTracking<T>(_ apply: () -> T, onChange: @autoclosure () -> @Sendable () -> Void) -> T {
    let list = ZRAccessList()
    let previous = pthread_getspecific(zrTrackingKey)
    pthread_setspecific(zrTrackingKey, Unmanaged.passUnretained(list).toOpaque())
    let result = apply()
    pthread_setspecific(zrTrackingKey, previous)
    if !list.entries.isEmpty {
        let action = onChange()
        let fired = ZRFiredOnce()
        var ids: [(ZRObservationContext, Int)] = []
        for (_, (ctx, paths)) in list.entries {
            let id = ctx.register(paths) { if fired.claim() { action() } }
            ids.append((ctx, id))
        }
        fired.onClaim = { for (ctx, id) in ids { ctx.cancel(id) } }
    }
    return result
}

final class ZRFiredOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    var onClaim: (() -> Void)?
    func claim() -> Bool {
        lock.lock(); let first = !done; done = true; let c = onClaim; lock.unlock()
        if first { c?() }
        return first
    }
}
