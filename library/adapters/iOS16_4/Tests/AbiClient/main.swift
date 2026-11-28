// ABI test client for ZirconiOS164Compat. Compiled with deployment iOS 16.4, so it
// strongly imports the same 13 symbols as Instagram 457's 16.4 gated code.
// Pass criterion: every step completes in both runs (baseline = Apple's SwiftUI,
// patched = imports retargeted to the module). Values that intentionally differ
// (identity modifiers) are printed as "info".
import SwiftUI
import UIKit
import MediaAccessibility

func say(_ s: String) { print("ZTEST \(s)"); fflush(stdout) }

struct Probe: View {
    var body: some View {
        ScrollView { Text("zircon").padding() }
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .presentationBackground(Color.red)
            .presentationBackgroundInteraction(.enabled)
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        say("T1 dimFlashing=\(MADimFlashingLightsEnabled())")
        if #available(iOS 17.0, *) {
            let shape = ButtonBorderShape.circle
            say("T2 borderShape.ok=\(String(describing: shape).isEmpty == false)")
        }
        let hc = UIHostingController(rootView: Probe())
        hc.safeAreaRegions = []
        say("T3 safeAreaRegions.set=ok")
        let w = UIWindow(frame: UIScreen.main.bounds); w.rootViewController = hc; w.makeKeyAndVisible(); window = w
        hc.view.setNeedsLayout(); hc.view.layoutIfNeeded()
        say("T4 hosted.layout.ok size=\(Int(hc.view.bounds.width))x\(Int(hc.view.bounds.height))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            say("T5 rendered.subviews=\(hc.view.subviews.count > 0)")
            say("DONE"); exit(0)
        }
        return true
    }
}
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
