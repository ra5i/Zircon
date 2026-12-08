import AppKit
import SwiftUI

@main
struct ZirconRCApp: App {
    @StateObject private var model = RCModel()

    init() {
        // Every pointer sample becomes a touch sample; merged events make iOS see jerky drags.
        NSEvent.isMouseCoalescingEnabled = false
    }

    var body: some Scene {
        WindowGroup("Zircon RC") {
            ContentView(model: model)
                .frame(minWidth: 240, idealWidth: 390, minHeight: 520, idealHeight: 844)
        }
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 390, height: 844)
        .commands {
            CommandMenu("Phone") {
                Button("Home") { model.home() }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button("App Switcher") { model.appSwitcher() }.keyboardShortcut("a", modifiers: [.command, .shift])
                Divider()
                Button("Diagnostics") { model.showDiagnostics.toggle() }.keyboardShortcut("d", modifiers: [.command, .option])
                Button("Disconnect") { model.disconnect() }.disabled(model.state != .live)
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: RCModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PhoneScreen(model: model)
                .opacity(model.state == .live ? 1 : 0)
            if model.state != .live {
                StatusPanel(model: model)
                    .padding(24)
            }
            if model.showDiagnostics && model.state == .live {
                VStack {
                    Spacer()
                    Diagnostics(stats: model.stats, frameAge: model.lastFrameAge)
                        .padding(12)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                LinkStatus(model: model)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.appSwitcher() } label: { Image(systemName: "square.stack") }
                    .help("App Switcher (⇧⌘A)")
                    .accessibilityLabel("App Switcher")
                    .disabled(model.state != .live)
                Button { model.home() } label: { Image(systemName: "house") }
                    .help("Home (⇧⌘H)")
                    .accessibilityLabel("Home")
                    .disabled(model.state != .live)
            }
        }
    }
}

/// The signature detail: one dot that is green only while an authenticated stream is live.
struct LinkStatus: View {
    @ObservedObject var model: RCModel
    var live: Bool { model.state == .live && model.lastFrameAge < 2.5 }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(live ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 8, height: 8)
            Text(model.state == .live ? (model.deviceName.isEmpty ? "iPhone" : model.deviceName) : "Not connected")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(live ? "Connected to \(model.deviceName)" : "Not connected")
    }
}

struct StatusPanel: View {
    @ObservedObject var model: RCModel

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if model.state == .notPaired {
                Button("Pair with iPhone") { model.pair() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            if model.state == .searching || model.state == .connecting || model.state == .pairing {
                ProgressView().controlSize(.small)
            }
        }
        .padding(24)
        .frame(maxWidth: 300)
        .modifier(GlassPanel())
    }

    private var symbol: String {
        switch model.state {
        case .noDevice: "cable.connector"
        case .notPaired, .pairing: "lock"
        case .failed: "exclamationmark.triangle"
        default: "iphone"
        }
    }

    private var title: String {
        switch model.state {
        case .searching: "Looking for your iPhone"
        case .noDevice: "Connect your iPhone"
        case .notPaired: "Pair this Mac"
        case .pairing: "Pairing"
        case .connecting: "Connecting"
        case .failed: "Can't show the iPhone"
        case .live: ""
        }
    }

    private var detail: String {
        switch model.state {
        case .searching, .connecting: "Over USB"
        case .noDevice: "Use a data cable, unlock the iPhone and tap Trust"
        case .notPaired: "Zircon RC only accepts Macs you pair. Pairing uses your USB access key and works once per Mac."
        case .pairing: "Installing this Mac's key on the iPhone"
        case .failed(let m): m + ". Retrying."
        case .live: ""
        }
    }
}

struct Diagnostics: View {
    let stats: RCModel.Stats
    let frameAge: Double

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            row("Video", "\(stats.width)×\(stats.height) HEVC")
            row("Received", String(format: "%.0f fps · %.1f Mbit/s", stats.fps, stats.mbps))
            row("Round trip", String(format: "%.1f ms", stats.rttMs))
            row("Phone", "\(stats.phoneFresh) fresh of \(stats.phoneCaptures) captures, \(stats.phoneDropped) dropped")
            row("Recovery", "\(stats.keyframes) keyframes, \(stats.decodeErrors) decode errors")
            row("Last frame", String(format: "%.2f s ago", frameAge))
        }
        .font(.caption.monospacedDigit())
        .padding(12)
        .modifier(GlassPanel())
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v)
        }
    }
}

struct GlassPanel: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 16))
        } else {
            content.background(.regularMaterial, in: .rect(cornerRadius: 16))
        }
    }
}
