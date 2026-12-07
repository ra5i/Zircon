// ZirconActivityKitCompat — ZIRCON Library module for finding ZIR-LDR-0001.
//
// Provides the nine ActivityKit entry points that iOS 16.2 introduced, built
// only on the iOS 16.1 API, so an app that strongly links them can load and run
// Live Activities on iOS 16.1.x. Each public entry point here is exported under
// the exact ActivityKit mangled name with linker -alias (see build.sh).
//
// Deliberately does NOT reference any iOS 16.2+ ActivityKit symbol: aliases with
// the same names live in this image, and the linker would bind such references
// to the aliases themselves. Behaviour differences from 16.2 (documented):
//   * staleDate / relevanceScore are kept in the value but not sent to the
//     system (iOS 16.1 has no such concept);
//   * Activity.content builds a value from contentState (staleDate nil, score 0).
// Owner: ZIRCON. Supports: iOS 16.1+. Tests: library/adapters/ActivityKit/Tests.

import ActivityKit
import Combine
import Foundation

/// Stand-in for ActivityKit.ActivityContent (iOS 16.2). Same generic signature,
/// so the calling convention (metadata + Decodable/Encodable/Hashable witness
/// tables) matches the original.
public struct ActivityContent<State> where State: Decodable, State: Encodable, State: Hashable {
    public let state: State
    public let staleDate: Date?
    public let relevanceScore: Double

    public init(state: State, staleDate: Date?, relevanceScore: Double = 0.0) {
        self.state = state
        self.staleDate = staleDate
        self.relevanceScore = relevanceScore
        ZirconTrace.hit("ActivityContent.init")
    }
}

@available(iOS 16.1, *)
extension Activity {
    /// -> Activity.request(attributes:content:pushType:)
    public static func _zircon_request(attributes: Attributes,
                                       content: ActivityContent<ContentState>,
                                       pushType: PushType?) throws -> Activity<Attributes> {
        ZirconTrace.hit("Activity.request")
        return try request(attributes: attributes, contentState: content.state, pushType: pushType)
    }

    /// -> Activity.update(_:)
    public func _zircon_update(_ content: ActivityContent<ContentState>) async {
        ZirconTrace.hit("Activity.update")
        await update(using: content.state)
    }

    /// -> Activity.update(_:alertConfiguration:)
    public func _zircon_update(_ content: ActivityContent<ContentState>,
                               alertConfiguration: AlertConfiguration?) async {
        ZirconTrace.hit("Activity.update.alert")
        await update(using: content.state, alertConfiguration: alertConfiguration)
    }

    /// -> Activity.end(_:dismissalPolicy:)
    public func _zircon_end(_ content: ActivityContent<ContentState>?,
                            dismissalPolicy: ActivityUIDismissalPolicy) async {
        ZirconTrace.hit("Activity.end")
        await end(using: content?.state, dismissalPolicy: dismissalPolicy)
    }

    /// -> Activity.content getter
    public var _zircon_content: ActivityContent<ContentState> {
        ZirconTrace.hit("Activity.content")
        return ActivityContent(state: contentState, staleDate: nil, relevanceScore: 0)
    }
}

/// -> Activity.ContentUpdates (iOS 16.2): the iOS 16.1 content-state stream with each state
/// wrapped in ActivityContent. Nested in Activity, like the original, so mangled-name lookups of
/// Activity<A>.ContentUpdates resolve to it with the same generic shape.
@available(iOS 16.1, *)
extension Activity {
    public struct _ZirconContentUpdates: AsyncSequence {
        public typealias Element = ActivityContent<Attributes.ContentState>
        let base: Activity<Attributes>.ContentStateUpdates
        public struct Iterator: AsyncIteratorProtocol {
            var base: Activity<Attributes>.ContentStateUpdates.Iterator
            public mutating func next() async -> ActivityContent<Attributes.ContentState>? {
                guard let state = await base.next() else { return nil }
                return ActivityContent(state: state, staleDate: nil, relevanceScore: 0)
            }
        }
        public func makeAsyncIterator() -> Iterator {
            ZirconTrace.hit("Activity.ContentUpdates.makeAsyncIterator")
            return Iterator(base: base.makeAsyncIterator())
        }
    }

    /// -> Activity.contentUpdates getter
    public var _zircon_contentUpdates: _ZirconContentUpdates {
        ZirconTrace.hit("Activity.contentUpdates")
        return _ZirconContentUpdates(base: contentStateUpdates)
    }
}

/// Push-to-start (iOS 17.2) does not exist on iOS 16: the system never issues a
/// push-to-start token, so the token is nil.
@available(iOS 16.1, *)
extension Activity {
    /// -> static Activity.pushToStartToken getter
    public static var _zircon_pushToStartToken: Data? {
        ZirconTrace.hit("Activity.pushToStartToken")
        return nil
    }

    /// -> static Activity.pushToStartTokenUpdates getter. On the iOS 16.1 runtime
    /// PushTokenUpdates is one 8-byte field that its iterator subscribes to as a
    /// Combine AnyPublisher<Data, Never> (seen on the 16.1 simulator: Iterator.next()
    /// reaches AnyPublisher.receive(subscriber:) through it). iOS 16 never issues
    /// push-to-start tokens, so the field holds a publisher that never emits: a
    /// `for await` over it waits, as it would on iOS 17 before a token exists.
    /// Any other layout stops with a clear message instead of guessing.
    public static var _zircon_pushToStartTokenUpdates: PushTokenUpdates {
        ZirconTrace.hit("Activity.pushToStartTokenUpdates")
        typealias Pub = AnyPublisher<Data, Never>
        guard MemoryLayout<PushTokenUpdates>.size == MemoryLayout<Pub>.size,
              MemoryLayout<PushTokenUpdates>.alignment == MemoryLayout<Pub>.alignment,
              _isBitwiseTakable(PushTokenUpdates.self) else {
            fatalError("ZIRCON: Activity.PushTokenUpdates has an unexpected layout (size \(MemoryLayout<PushTokenUpdates>.size))")
        }
        var pub: Pub? = Empty<Data, Never>(completeImmediately: false).eraseToAnyPublisher()
        // Move (not copy) the publisher into the returned value: ownership of its box transfers.
        return withUnsafeMutablePointer(to: &pub) { ptr -> PushTokenUpdates in
            let v = UnsafeRawPointer(ptr).load(as: PushTokenUpdates.self)
            UnsafeMutableRawPointer(ptr).storeBytes(of: 0, as: Int.self)   // Optional.none: nothing left to release
            return v
        }
    }
}

/// Optional, metadata-only trace (no values) so tests can prove which entry
/// points ran. Enabled only when ZIRCON_ADAPTER_TRACE=1.
enum ZirconTrace {
    static let enabled = ProcessInfo.processInfo.environment["ZIRCON_ADAPTER_TRACE"] == "1"
    static func hit(_ name: StaticString) {
        if enabled { print("[zircon-activitykit] \(name)") }
    }
}
