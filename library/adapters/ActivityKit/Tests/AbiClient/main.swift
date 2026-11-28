// ABI test client for ZirconActivityKitCompat (ZIR-PATCH-0001 Step 2).
// Compiled against the real iOS 16.2+ ActivityKit API, so it strongly imports
// the same nine symbols as Instagram 412. Run unpatched (baseline, real
// ActivityKit) and with its imports retargeted to the adapter; both runs must
// report identical results. Output lines start with "ZTEST".
import ActivityKit
import Foundation
import UIKit

struct ZAttr: ActivityAttributes {
    struct ContentState: Codable, Hashable { var v: Int; var label: String }
    var name: String
}

func say(_ s: String) { print("ZTEST \(s)"); fflush(stdout) }

/// ActivityKit applies updates asynchronously; wait (bounded) until `content` reflects `v`.
@MainActor
func waitForContent(_ a: Activity<ZAttr>, v: Int) async -> Int {
    // Task.sleep throws only on cancellation; the bounded loop then simply ends early.
    for _ in 0..<30 where a.content.state.v != v { try? await Task.sleep(nanoseconds: 100_000_000) }
    return a.content.state.v
}

@MainActor
func runTests() async {
    // T1: ActivityContent init + state getter + generic metadata (type descriptor)
    let c1 = ActivityContent(state: ZAttr.ContentState(v: 41, label: "a"), staleDate: nil, relevanceScore: 0.5)
    say("T1 content.state.v=\(c1.state.v) label=\(c1.state.label) type=\(String(describing: type(of: c1)).hasPrefix("ActivityContent"))")
    let boxed: [Any] = [c1, c1]                       // forces value-witness copy/destroy through metadata
    say("T1b boxed.count=\(boxed.count) first.v=\((boxed[0] as! ActivityContent<ZAttr.ContentState>).state.v)")

    // T2: enum case comparison (.stale)
    say("T2 activeIsStale=\(ActivityState.active == .stale) staleIsStale=\(ActivityState.stale == .stale)")

    // T3: request(attributes:content:pushType:) — success or a thrown error both exercise the ABI
    let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
    say("T3 activitiesEnabled=\(enabled)")
    do {
        let a = try Activity.request(attributes: ZAttr(name: "zircon"), content: c1, pushType: nil)
        say("T3 request=ok attrName=\(a.attributes.name)")
        // T4: content getter
        say("T4 content.state.v=\(a.content.state.v)")
        // T5: update(_:)
        await a.update(ActivityContent(state: ZAttr.ContentState(v: 42, label: "b"), staleDate: nil))
        say("T5 after update content.state.v=\(await waitForContent(a, v: 42))")
        // T6: update(_:alertConfiguration:)
        await a.update(ActivityContent(state: ZAttr.ContentState(v: 43, label: "c"), staleDate: nil), alertConfiguration: nil)
        say("T6 after update2 content.state.v=\(await waitForContent(a, v: 43))")
        // T7: state vs .stale
        say("T7 stateIsStale=\(a.activityState == .stale)")
        // T8: end(_:dismissalPolicy:)
        await a.end(ActivityContent(state: ZAttr.ContentState(v: 44, label: "d"), staleDate: nil), dismissalPolicy: .immediate)
        say("T8 end=ok stateAfterEnd=\(a.activityState)")
    } catch {
        say("T3 request=threw type=\(type(of: error)) desc=\(error)")
    }
    say("DONE")
    exit(0)
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Task { @MainActor in await runTests() }
        return true
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
