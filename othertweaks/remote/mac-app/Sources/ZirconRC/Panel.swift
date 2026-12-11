import SwiftUI

struct Panel: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(info)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            extra
        }
        .padding(24)
        .frame(maxWidth: 300)
        .modifier(Glass())
    }

    @ViewBuilder private var extra: some View {
        switch (model.tab, model.st) {
        case (_, .nopair) where model.tab == .usb:
            Button("Pair with iPhone") { model.pair() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case (.wifi, .nopair):
            Button("Use USB") { model.pick(.usb) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case (.wifi, .joining):
            ProgressView().controlSize(.small)
        case (.wifi, .fail) where model.more:
            ProgressView().controlSize(.small)
        case (.usb, .off):
            Button("Connect") { model.again() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case (.wifi, _):
            Finds(model: model)
        case (.usb, .looking), (.usb, .joining), (.usb, .pairing):
            ProgressView().controlSize(.small)
        default:
            EmptyView()
        }
    }

    private var icon: String {
        switch model.st {
        case .nodev: "cable.connector"
        case .nopair, .pairing: "lock"
        case .off: "pause.circle"
        case .fail: "exclamationmark.triangle"
        default: model.tab == .wifi ? "wifi" : "iphone"
        }
    }

    private var title: String {
        switch model.st {
        case .looking: "Looking for your iPhone"
        case .nodev: "Connect your iPhone"
        case .nopair: model.tab == .wifi ? "Pair over USB first" : "Pair this Mac"
        case .pairing: "Pairing"
        case .joining: "Connecting"
        case .idle: "Connect over Wi-Fi"
        case .off: "Disconnected"
        case .fail: "Can't show the iPhone"
        case .live: ""
        }
    }

    private var info: String {
        switch model.st {
        case .looking, .joining: model.tab == .wifi ? "Over Wi-Fi" : "Over USB"
        case .nodev: "Use a data cable, unlock the iPhone and tap Trust"
        case .nopair where model.tab == .wifi: "A Mac pairs once with a cable. After that Wi-Fi works without it."
        case .nopair: "Zircon RC only accepts Macs you pair. Pairing uses your USB access key and works once per Mac."
        case .pairing: "Installing this Mac's key on the iPhone"
        case .idle: wifiInfo
        case .off(let m): m == "Disconnected" ? "Nothing is being shown or controlled" : m
        case .fail(let m): model.tab == .wifi && !model.more ? m : m + (m.hasSuffix(".") ? "" : ".") + " Retrying."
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
            ForEach(model.peers) { p in
                Row(peer: p) { model.join(p) }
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
        .buttonStyle(.plain)
        .accessibilityLabel("Connect to \(peer.name)")
    }
}

struct Diag: View {
    let s: Model.Stats
    let age: Double

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            row("Video", "\(s.w)×\(s.h) HEVC")
            row("Received", String(format: "%.0f fps · %.1f Mbit/s", s.fps, s.mbps))
            row("Round trip", String(format: "%.1f ms", s.rtt))
            row("Phone", "\(s.fresh) fresh of \(s.cap) captures, \(s.drop) dropped")
            row("Recovery", "\(s.keys) keyframes, \(s.errs) decode errors")
            row("Last frame", String(format: "%.2f s ago", age))
        }
        .font(.caption.monospacedDigit())
        .padding(12)
        .modifier(Glass())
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
