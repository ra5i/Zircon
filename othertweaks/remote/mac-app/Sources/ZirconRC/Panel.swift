import SwiftUI

struct Panel: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, isActive: busyNow)
            Text(title).font(.headline).contentTransition(.opacity)
            Text(info)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
            extra
        }
        .animation(.smooth(duration: 0.35), value: title)
        .animation(.smooth(duration: 0.35), value: info)
        .padding(24)
        .frame(maxWidth: 300)
        .modifier(Glass())
    }

    @ViewBuilder private var extra: some View {
        switch (model.tab, model.st) {
        case (.show, _):
            if !model.cast {
                Button("Open AirPlay Settings") { NSWorkspace.shared.open(Cast.pane) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        case (_, .nopair) where model.wire:
            Button("Pair with iPhone") { model.pair() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case (_, .nopair):
            Button("Use USB") { model.pick(.usb) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case (_, .joining) where model.find:
            ProgressView().controlSize(.small)
        case (_, .fail) where model.find && model.more:
            ProgressView().controlSize(.small)
        case (_, .off) where model.wire:
            Button("Connect") { model.again() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case _ where model.find:
            Finds(model: model)
        case (.usb, .looking), (.usb, .joining), (.usb, .pairing):
            ProgressView().controlSize(.small)
        default:
            EmptyView()
        }
    }

    private var busyNow: Bool {
        switch model.st {
        case .looking, .joining, .pairing: true
        default: model.busy
        }
    }

    private var icon: String {
        if model.tab == .show { return "airplay.video" }
        return face
    }

    private var face: String {
        switch model.st {
        case .nodev: "cable.connector"
        case .nopair, .pairing: "lock"
        case .off: "pause.circle"
        case .fail: "exclamationmark.triangle"
        default: model.find ? "wifi" : "iphone"
        }
    }

    private var title: String {
        if model.tab == .show { return model.cast ? "Ready to mirror" : "Turn on AirPlay Receiver" }
        return switch model.st {
        case .looking: "Looking for your iPhone"
        case .nodev: "Connect your iPhone"
        case .nopair: model.find ? "Pair over USB first" : "Pair this Mac"
        case .pairing: "Pairing"
        case .joining: "Connecting"
        case .idle: "Connect over Wi-Fi"
        case .off: "Disconnected"
        case .fail: "Can't show the iPhone"
        case .live: ""
        }
    }

    private var info: String {
        if model.tab == .show {
            return model.cast
                ? "On the iPhone, open Control Center, tap Screen Mirroring and choose \(Host.current().localizedName ?? "this Mac"). Type the code from this screen if it asks. Sound plays on the speaker picked above."
                : "This Mac can't be seen by your iPhone yet. Open the settings and turn on AirPlay Receiver. You only do this once."
        }
        return switch model.st {
        case .looking, .joining: model.find ? "Over Wi-Fi" : "Over USB"
        case .nodev: "Use a data cable, unlock the iPhone and tap Trust"
        case .nopair where model.find: "A Mac pairs once with a cable. After that Wi-Fi works without it."
        case .nopair: "Zircon RC only accepts Macs you pair. Pairing uses your USB access key and works once per Mac."
        case .pairing: "Installing this Mac's key on the iPhone"
        case .idle: wifiInfo
        case .off(let m): m == "Disconnected" ? "Nothing is being shown or controlled" : m
        case .fail(let m): model.find && !model.more ? m : m + (m.hasSuffix(".") ? "" : ".") + " Retrying."
        case .live: ""
        }
    }

    private var wifiInfo: String {
        if model.busy { return "Searching" }
        if model.done, model.peers.isEmpty {
            return model.deny
                ? "Allow Zircon RC to find devices on your local network in System Settings, Privacy & Security, Local Network."
                : "No iPhone found. Make sure Host is on and both are on the same Wi-Fi."
        }
        if !model.peers.isEmpty { return "Choose an iPhone" }
        return "On the iPhone, open Zircon RC and tap Host. Both must be on the same Wi-Fi."
    }
}

struct Finds: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 12) {
            if model.busy { ProgressView().controlSize(.small) }
            if !model.peers.isEmpty {
                if model.peers.count > 3 {
                    ScrollView { list }.frame(maxHeight: 180)
                } else {
                    list
                }
            }
            Button(model.busy ? "Searching" : model.done ? "Search again" : "Search nearby") { model.seek() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.busy)
        }
    }
}

extension Finds {
    var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.peers.enumerated()), id: \.element.id) { i, p in
                Row(peer: p) { model.join(p) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.spring(duration: 0.45, bounce: 0.15).delay(0.06 * Double(i)), value: model.peers.count)
                if p != model.peers.last { Divider() }
            }
        }
    }
}

struct Row: View {
    let peer: Peer
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            HStack(spacing: 10) {
                Image(systemName: "iphone").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(peer.name).lineLimit(1)
                    Text(peer.host).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityLabel("Connect to \(peer.name)")
    }
}

struct Diag: View {
    let s: Model.Stats
    let age: Double

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            row("Video", "\(s.w)×\(s.h) HEVC")
            row("Received", String(format: "%.0f fps · %.1f of %.0f Mbit/s", s.fps, s.mbps, s.rate))
            row("Round trip", String(format: "%.1f ms", s.rtt))
            row("Phone", "\(s.fresh) fresh of \(s.cap) captures, \(s.drop) dropped, \(s.skip) waits")
            row("Recovery", "\(s.keys) keyframes, \(s.errs) decode errors")
            row("Sound", s.snd)
            row("Last frame", String(format: "%.2f s ago", age))
        }
        .font(.caption.monospacedDigit())
        .padding(16)
        .fixedSize()
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v)
        }
    }
}

struct Glass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 16))
        } else {
            content.background(.regularMaterial, in: .rect(cornerRadius: 16))
        }
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .opacity(c.isPressed ? 0.55 : 1)
            .scaleEffect(c.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.2), value: c.isPressed)
    }
}
