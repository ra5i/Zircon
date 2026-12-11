import AppKit
import SwiftUI

@main
struct ZirconRCApp: App {
    @StateObject private var model = Model()

    init() { NSEvent.isMouseCoalescingEnabled = false }

    var body: some Scene {
        WindowGroup("Zircon RC") {
            Main(model: model)
                .frame(minWidth: 320, idealWidth: 390, minHeight: 520, idealHeight: 844)
        }
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 390, height: 844)
        .commands {
            CommandMenu("Phone") {
                Button("Home") { model.home() }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button("App Switcher") { model.apps() }.keyboardShortcut("a", modifiers: [.command, .shift])
                Divider()
                Button("USB") { model.pick(.usb) }.keyboardShortcut("1", modifiers: .command)
                Button("Wireless") { model.pick(.wifi) }.keyboardShortcut("2", modifiers: .command)
                Divider()
                Button("Diagnostics") { model.diag.toggle() }.keyboardShortcut("d", modifiers: [.command, .option])
                Button("Disconnect") { model.leave() }.disabled(model.st != .live)
            }
        }
    }
}

struct Main: View {
    @ObservedObject var model: Model

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Phone(model: model)
                .opacity(model.st == .live ? 1 : 0)
            if model.st != .live {
                Panel(model: model).padding(24)
            }
            if model.st == .live && model.age > 3 {
                Text("Waiting for the iPhone")
                    .font(.callout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .modifier(Glass())
            }
            if model.diag && model.st == .live {
                VStack {
                    Spacer()
                    Diag(s: model.stat, age: model.age).padding(12)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Connection", selection: Binding(get: { model.tab }, set: { model.pick($0) })) {
                    Text("USB").tag(Model.Tab.usb)
                    Text("Wireless").tag(Model.Tab.wifi)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 140)
                .disabled(model.st == .pairing)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.apps() } label: { Image(systemName: "square.stack") }
                    .help("App Switcher (⇧⌘A)")
                    .accessibilityLabel("App Switcher")
                    .disabled(model.st != .live)
                Button { model.home() } label: { Image(systemName: "house") }
                    .help("Home (⇧⌘H)")
                    .accessibilityLabel("Home")
                    .disabled(model.st != .live)
            }
        }
    }
}
