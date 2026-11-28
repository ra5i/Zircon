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

/// Optional, metadata-only trace (no values) so tests can prove which entry
/// points ran. Enabled only when ZIRCON_ADAPTER_TRACE=1.
enum ZirconTrace {
    static let enabled = ProcessInfo.processInfo.environment["ZIRCON_ADAPTER_TRACE"] == "1"
    static func hit(_ name: StaticString) {
        if enabled { print("[zircon-activitykit] \(name)") }
    }
}
