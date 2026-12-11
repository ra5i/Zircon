import SwiftUI

struct Prefs: View {
    @ObservedObject var model: Model
    @AppStorage("wasd") private var wasd = true
    @AppStorage("flipad") private var flip = false

    var body: some View {
        Form {
            Section("Connection") {
                row("Status", model.st == .live ? "Connected" : "Not connected")
                if model.st == .live {
                    row("iPhone", model.name)
                    row("Over", model.via)
                    row("iPhone address", model.via == "Wi-Fi" ? model.peer?.host ?? "unknown" : "USB cable")
                    row("Ports", "\(ZR.cport) control, \(ZR.mport) video")
                    row("Round trip", String(format: "%.1f ms", model.stat.rtt))
                    row("Video", "\(model.stat.w)×\(model.stat.h), \(Int(model.stat.fps)) fps")
                }
                row("This Mac", mine)
            }
            Section("Keys") {
                Toggle("Use W A S D to move", isOn: $wasd)
                Toggle("Reverse A and D", isOn: $flip)
                Text("A swipes right and D swipes left. W shows the app switcher and S goes home. They stop working while you type.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("About") {
                row("Version", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                row("Protocol", "\(ZR.ver)")
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var mine: String {
        let a = Net.mine().map { Net.text($0.ip) }
        return a.isEmpty ? "No network" : a.joined(separator: ", ")
    }

    private func row(_ k: String, _ v: String) -> some View {
        LabeledContent(k) { Text(v).textSelection(.enabled).monospacedDigit() }
    }
}
