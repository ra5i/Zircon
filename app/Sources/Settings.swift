import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var session: Session
    @AppStorage("debugMode") private var debugMode = false
    @AppStorage("checkCopy") private var checkCopy = false
    @AppStorage("sounds") private var sounds = true
    @AppStorage("haptics") private var haptics = true

    let chooseTheme: () -> Void

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }

    var body: some View {
        NavigationView { form }.navigationViewStyle(.stack)
    }

    private var themeLabel: some View {
        HStack {
            Label("Theme", systemImage: "paintpalette").foregroundColor(Palette.ink)
            Spacer()
            Text(Theme.current.name).foregroundColor(Palette.secondary)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(Palette.secondary.opacity(0.6))
        }
    }

    private var themeLink: some View {
        Button(action: chooseTheme) { themeLabel }
    }

    private var form: some View {
            Form {
                Section {
                    themeLink
                } header: {
                    Text("Appearance")
                }
                .themedRow()

                Section {
                    Toggle(isOn: $sounds) {
                        Label("Sounds", systemImage: "speaker.wave.2")
                    }
                    .onChange(of: sounds) { on in if on { Feedback.preview() } }
                    Toggle(isOn: $haptics) {
                        Label("Haptics", systemImage: "iphone.radiowaves.left.and.right")
                    }
                    .onChange(of: haptics) { _ in Feedback.tap() }
                } header: {
                    Text("Feedback")
                }
                .themedRow()

                Section {
                    Toggle(isOn: $debugMode.animation()) {
                        Label("Debug mode", systemImage: "ladybug")
                    }
                    NavigationLink(destination: LogsView(folder: session.logFolder)) {
                        Label("Debug logs", systemImage: "folder")
                    }
                } header: {
                    Text("Debugging")
                }
                .themedRow()

                Section {
                    Toggle(isOn: $checkCopy) {
                        Label("Check copy after patching", systemImage: "checkmark.shield")
                    }
                } header: {
                    Text("Patching")
                } footer: {
                    Text("Checks the archive's structure after writing. It doesn't run the app.")
                }
                .themedRow()

                UpdatesSection()
                .themedRow()

                Section("About") {
                    Row(title: "Version", value: version)
                    Row(title: "Jailbreak", value: session.engine.flavor)
                    Row(title: "Device", value: "\(Device.model), iOS \(UIDevice.current.systemVersion)")
                    NavigationLink("Paths") { PathsView() }
                }
                .themedRow()

                Section {
                    Link(destination: URL(string: "https://github.com/ra5i/Zircon")!) {
                        Label("Source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    Link(destination: URL(string: "https://github.com/ra5i/Zircon/issues/new")!) {
                        Label("Report a problem", systemImage: "exclamationmark.bubble")
                    }
                }
                .themedRow()
            }
            .themedList()
            .toggleStyle(SwitchToggleStyle(tint: Palette.toggle))
            .navigationTitle("Settings")
    }
}


struct Row: View {
    let title: String
    let value: String
    var mono = false
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 16)
            Text(value)
                .font(mono ? .system(.footnote, design: .monospaced) : .body)
                .foregroundColor(Palette.secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The run logs in Documents/Zircon/Logs, newest first.
struct LogsView: View {
    let folder: URL
    @State private var files: [URL] = []
    @State private var confirmDelete = false

    var body: some View {
        List {
            if files.isEmpty {
                Text("No logs yet")
                    .foregroundColor(Palette.secondary)
            }
            ForEach(files, id: \.self) { url in
                NavigationLink(destination: LogView(url: url)) { LogRow(url: url) }
                    .themedRow()
                    .swipeActions {
                        Button(role: .destructive) { delete([url]) } label: { Label("Delete", systemImage: "trash") }
                        Button { Share.saveToFiles([url]) } label: { Label("Save", systemImage: "folder") }
                            .tint(.blue)
                    }
            }
        }
        .themedList()
        .navigationTitle("Debug logs")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Button { exportAll() } label: { Label("Save all to Files", systemImage: "folder") }
                    Button { UIPasteboard.general.string = combined() } label: { Label("Copy all", systemImage: "doc.on.doc") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete all", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
                .disabled(files.isEmpty)
            }
        }
        .confirmationDialog("Delete all \(files.count) logs?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete all", role: .destructive) { delete(files) }
        }
        .onAppear(perform: load)
        .refreshable { load() }
    }

    private func load() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        withAnimation { files = urls.filter { $0.pathExtension == "log" }.sorted { $0.lastPathComponent > $1.lastPathComponent } }
    }

    /// Every log in one text file, oldest first, so it can be attached to an issue as a single file.
    private func combined() -> String {
        files.reversed().map { url in
            "===== \(url.lastPathComponent) =====\n" + ((try? String(contentsOf: url, encoding: .utf8)) ?? "(unreadable)")
        }.joined(separator: "\n")
    }

    private func exportAll() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Zircon logs.txt")
        do {
            try combined().write(to: url, atomically: true, encoding: .utf8)
            Share.saveToFiles([url])
        } catch {
            UIPasteboard.general.string = combined()
        }
    }

    private func delete(_ urls: [URL]) {
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
        load()
    }
}

private struct LogRow: View {
    let url: URL
    private var parts: (date: String, verb: String, app: String) {
        let name = url.deletingPathExtension().lastPathComponent
        let pieces = name.split(separator: " ", maxSplits: 3).map(String.init)
        guard pieces.count >= 3 else { return ("", "", name) }
        let time = pieces[1].replacingOccurrences(of: ".", with: ":")
        return ("\(pieces[0]) \(time)", pieces[2], pieces.count > 3 ? pieces[3] : "")
    }
    private var failed: Bool {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        return !text.contains("Exit code 0 ")
    }
    private var title: String {
        let op = parts.verb == "patch" ? "Patch" : parts.verb == "inspect" ? "Inspection" : parts.verb.capitalized
        return "\(op) \(failed ? "failed" : "completed")"
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: failed ? "xmark" : "checkmark").font(.caption.weight(.bold))
                .foregroundColor(failed ? Palette.bad : Palette.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundColor(failed ? Palette.bad : Palette.ink)
                Text(parts.app.isEmpty ? parts.date : "\(parts.app) · \(parts.date)")
                    .font(.caption.monospacedDigit()).foregroundColor(Palette.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct LogView: View {
    let url: URL
    @State private var text = ""
    @State private var copied = false

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle(url.deletingPathExtension().lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    UIPasteboard.general.string = text
                    withAnimation { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { withAnimation { copied = false } }
                } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                .accessibilityLabel("Copy log")
                Button { Share.saveToFiles([url]) } label: { Image(systemName: "folder") }
                    .accessibilityLabel("Save log to Files")
            }
        }
        .onAppear { text = (try? String(contentsOf: url, encoding: .utf8)) ?? "Couldn't read \(url.path)." }
    }
}

/// The full theme gallery, shown as a sheet. Only the list inside is rebuilt when the theme
/// changes, so the sheet stays open while you try themes.
struct ThemeSheet: View {
    @AppStorage("theme") private var themeID = Theme.paper.id
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let _ = Theme.select(themeID)
        NavigationView {
            List {
                Section { ThemePicker() }.themedRow()
            }
            .themedList()
            .id(themeID)
            .transition(.opacity)
            .navigationTitle("Theme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.font(.body.weight(.semibold)).foregroundColor(Palette.accent)
                }
            }
        }
        .navigationViewStyle(.stack)
        .tint(Palette.accent)
    }
}

/// Where Zircon's parts live on this phone. Tap a path to copy it.
struct PathsView: View {
    @EnvironmentObject var session: Session
    @State private var copied: String?
    var body: some View {
        List {
            ForEach([("Patcher", session.engine.script), ("Python", session.engine.python),
                     ("Copies", session.outputFolder.path), ("Logs", session.logFolder.path)], id: \.0) { item in
                Button {
                    UIPasteboard.general.string = item.1
                    withAnimation(.easeOut(duration: 0.2)) { copied = item.0 }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.0).foregroundColor(Palette.ink)
                            Spacer()
                            if copied == item.0 { Label("Copied", systemImage: "checkmark").font(.caption.weight(.semibold)).foregroundColor(Palette.ok) }
                        }
                        Text(item.1).font(.system(.footnote, design: .monospaced)).foregroundColor(Palette.secondary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)
                }
                .accessibilityHint("Copies the path")
            }
            .themedRow()
        }
        .themedList()
        .navigationTitle("Paths")
        .navigationBarTitleDisplayMode(.inline)
    }
}
