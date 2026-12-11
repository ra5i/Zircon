import AppKit
import SwiftUI

@main
struct ZirconRCApp: App {
    @StateObject private var model = Model()

    init() {
        NSEvent.isMouseCoalescingEnabled = false
        if let u = Bundle.main.url(forResource: "Zircon RC", withExtension: "icns"), let i = NSImage(contentsOf: u) { NSApplication.shared.applicationIconImage = i }
    }

    var body: some Scene {
        WindowGroup("Zircon RC") {
            Main(model: model)
                .frame(minWidth: 470, idealWidth: 470, minHeight: 520, idealHeight: 844)
        }
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 470, height: 866)
        .commands { Cmds(model: model) }

        Settings { Prefs(model: model) }

        Window("Connection Details", id: "diag") {
            Diag(s: model.stat, age: model.age)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

struct Cmds: Commands {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var open

    var body: some Commands {
        CommandMenu("Phone") {
            Button("Home") { model.home(); model.tick_ += 1 }.keyboardShortcut("h", modifiers: [.command, .shift])
            Button("App Switcher") { model.apps() }.keyboardShortcut("a", modifiers: [.command, .shift])
            Divider()
            Button("Mirror") { model.pick(.show) }.keyboardShortcut("1", modifiers: .command)
            Button("USB") { model.pick(.usb) }.keyboardShortcut("2", modifiers: .command)
            Button("Wireless") { model.pick(.wifi) }.keyboardShortcut("3", modifiers: .command)
            Divider()
            Menu("Play Sound On") { Speak(model: model) }
            Divider()
            Button("Connection Details") { open(id: "diag") }.keyboardShortcut("d", modifiers: [.command, .option])
            Button("Disconnect") { model.leave() }.disabled(model.st != .live)
        }
    }
}

struct Speak: View {
    @ObservedObject var model: Model

    var body: some View {
        if model.tab == .show {
            ForEach(model.outs) { o in
                Toggle(o.name, isOn: Binding(get: { model.main == o.uid }, set: { _ in model.route(o.uid) }))
            }
        } else {
            Toggle("System Default", isOn: pick(nil))
            Divider()
            ForEach(model.outs) { o in Toggle(o.name, isOn: pick(o.uid)) }
            Divider()
            Toggle("Mute", isOn: Binding(get: { model.mute }, set: { _ in model.hush() }))
        }
    }

    private func pick(_ uid: String?) -> Binding<Bool> {
        Binding(get: { !model.mute && model.out == uid }, set: { _ in model.choose(uid) })
    }
}

struct Main: View {
    @ObservedObject var model: Model

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Phone(model: model)
                .opacity(model.st == .live ? 1 : 0)
                .scaleEffect(model.st == .live ? 1 : 0.97)
                .blur(radius: model.st == .live ? 0 : 6)
            if model.st != .live {
                Panel(model: model).padding(24)
                    .transition(.asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity), removal: .scale(scale: 1.04).combined(with: .opacity)))
            }
            if model.st == .live && model.age > 3 {
                Text("Waiting for the iPhone")
                    .font(.callout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .modifier(Glass())
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.12), value: model.st == .live)
        .animation(.smooth(duration: 0.3), value: model.age > 3)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("Connection", selection: Binding(get: { model.tab }, set: { model.pick($0) })) {
                    Image(systemName: "airplay.video").accessibilityLabel("Mirror").tag(Model.Tab.show)
                    Image(systemName: "cable.connector").accessibilityLabel("USB").tag(Model.Tab.usb)
                    Image(systemName: "wifi").accessibilityLabel("Wireless").tag(Model.Tab.wifi)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 144)
                .animation(.smooth, value: model.tab)
                .help("Mirror, USB or Wireless")
                .disabled(model.st == .pairing)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Menu { Speak(model: model) } label: {
                    Image(systemName: model.tab != .show && (model.mute || model.mono) ? "speaker.slash" : "speaker.wave.2")
                }
                .help("Play sound on")
                .accessibilityLabel("Play sound on")
                Button { model.typing ? model.plain() : model.typed() } label: {
                    Image(systemName: model.typing ? "keyboard.fill" : "keyboard")
                        .symbolEffect(.bounce, value: model.typing)
                }
                .help(model.typing ? "Typing: W A S D type letters. Press Esc to use them as arrows" : "W A S D move: A and D swipe, W shows apps, S goes home. Click to type")
                .accessibilityLabel("Typing mode")
                .disabled(model.st != .live)
                SettingsLink { Image(systemName: "gearshape") }
                    .help("Settings (⌘,)")
                    .accessibilityLabel("Settings")
                Button { model.home() } label: { Image(systemName: "house").symbolEffect(.bounce, value: model.tick_) }
                    .help("Home (⇧⌘H)")
                    .accessibilityLabel("Home")
                    .disabled(model.st != .live)
            }
        }
    }
}
