import SwiftUI
import UniformTypeIdentifiers

@main
struct ZirconApp: App {
    @StateObject private var session = Session()
    @StateObject private var updates = Updates()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup { RootView().environmentObject(session).environmentObject(updates) }
            .onChange(of: phase) { p in if p == .active { updates.checkIfDue() } }
    }
}

struct RootView: View {
    @EnvironmentObject var session: Session
    @AppStorage("theme") private var themeID = Theme.paper.id
    @State private var tab = Tab.patcher
    // The theme gallery is a sheet attached outside the `.id` below, so rebuilding the tabs for new
    // colours never closes it.
    @State private var choosingTheme = false

    enum Tab: Hashable { case patcher, copies, settings }

    var body: some View {
        // Palette reads Theme.current, so set it before any child body runs; `.id` rebuilds the tree
        // with the new colours while `tab` (held here) keeps the user on the same tab.
        let _ = Theme.select(themeID)
        TabView(selection: $tab) {
            PatcherView()
                .tabItem { Label("Patcher", systemImage: "wrench.and.screwdriver") }
                .tag(Tab.patcher)
            CopiesView { tab = .patcher }
                .tabItem { Label("Copies", systemImage: "tray.full") }
                .tag(Tab.copies)
            SettingsView { choosingTheme = true }
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .tint(Palette.accent)
        .id(themeID)
        .transition(.opacity)
        .sheet(isPresented: $choosingTheme) { ThemeSheet() }
        .onOpenURL { url in
            choosingTheme = false
            tab = .patcher
            session.open(url)
        }
        .alert("A patch is running", isPresented: $session.refused) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Stop it or let it finish, then open the file again.")
        }
        .onAppear { Theme.applyStyle() }
        .onChange(of: tab) { _ in Feedback.tap() }
    }
}

struct PatcherView: View {
    @EnvironmentObject var session: Session
    @AppStorage("debugMode") private var debugMode = false
    @State private var picking = false
    @State private var choosingFrameworks = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header.padding(.bottom, 8)
                    UpdateBanner()
                    if let file = session.file {
                        FileRow(file: file, canChange: !session.isBusy) { picking = true }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    content
                        .id(session.state.key)
                        .transition(.asymmetric(insertion: .offset(y: 8).combined(with: .opacity),
                                                removal: .opacity))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .animation(.easeOut(duration: 0.24), value: session.state.key)
                .animation(.easeOut(duration: 0.24), value: session.file)
            }
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(.bar) }
            .background(Backdrop())
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $picking) {
            IPAPicker { url in session.choose(url) }.ignoresSafeArea()
        }
        .confirmationDialog(conflictTitle, isPresented: Binding(get: { session.conflict != nil },
                                                               set: { if !$0 { session.conflict = nil } }),
                            titleVisibility: .visible) {
            if let existing = session.conflict {
                Button("Save as \(session.freeName(near: existing).lastPathComponent)") {
                    session.patch(to: session.freeName(near: existing), replace: false)
                }
                Button("Replace", role: .destructive) { session.patch(to: existing, replace: true) }
                Button("Cancel", role: .cancel) { session.conflict = nil }
            }
        }
    }

    private var conflictTitle: String {
        "\(session.conflict?.lastPathComponent ?? "This copy") exists"
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Mark(busy: session.isBusy).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("Zircon").font(.title2.weight(.bold)).tracking(-0.4)
                Text("Newer apps on older iOS").font(.footnote).foregroundColor(Palette.secondary)
            }
            Spacer()
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var content: some View {
        switch session.state {
        case .empty:
            VStack(spacing: 14) {
                Button { picking = true } label: { DropZone() }.buttonStyle(PressStyle())
            }
        case .reading:
            Card {
                HStack(spacing: 12) {
                    Spinner().frame(width: 22, height: 22)
                    Text("Reading app").font(.body.weight(.semibold))
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
            }
        case .ready(let report):
            Card {
                AppTitle(report: report, status: session.isCustom ? "Not tested" : report.status)
                Facts(report: report, adds: session.chosen, custom: session.isCustom) { choosingFrameworks = true }
                if session.chosen.isEmpty {
                    PrimaryButton("Choose components") { choosingFrameworks = true }
                    Text("Select at least one component to patch.").font(.footnote).foregroundColor(Palette.secondary)
                } else {
                    Rule()
                    Customize(report: report)
                    PrimaryButton("Patch IPA") { session.requestPatch() }
                        .disabled(!session.bundleIDValid)
                        .opacity(session.bundleIDValid ? 1 : 0.45)
                }
            }
            .sheet(isPresented: $choosingFrameworks) {
                FrameworkPicker(report: report).environmentObject(session)
            }
        case .unsupported(let report):
            UnsupportedCard(report: report) { picking = true }
        case .patching:
            Card {
                StepList(steps: session.steps)
                if debugMode { LogDisclosure(lines: session.console) }
                if session.stopping {
                    HStack(spacing: 10) {
                        Spinner().frame(width: 18, height: 18)
                        Text("Stopping…").font(.body.weight(.medium)).foregroundColor(Palette.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                } else {
                    SecondaryButton("Stop") { session.cancel() }
                }
            }
        case .finished(let done):
            Card {
                StepList(steps: session.steps)
                HStack(spacing: 14) {
                    SuccessBadge().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Copy ready").font(.title3.weight(.semibold))
                        Text(done.output.lastPathComponent).font(.system(.footnote, design: .monospaced))
                            .foregroundColor(Palette.secondary).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                    }
                }
                .accessibilityElement(children: .combine)
                PrimaryButton("Install with TrollStore", icon: "square.and.arrow.up") {
                    Share.present([done.output])
                }
                Button("Patch another IPA") { picking = true }
                    .font(.subheadline.weight(.medium)).foregroundColor(Palette.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        case .stopped(let report):
            Card {
                AppTitle(report: report)
                Text("Stopped. No copy was saved.").foregroundColor(Palette.secondary)
                PrimaryButton("Patch IPA") { session.requestPatch() }
            }
        case .failed(let failure):
            FailureCard(failure: failure, steps: session.steps, debugMode: debugMode,
                        pickAnother: { picking = true }, retry: { session.retry() })
        }
    }
}

/// Hairline divider that works on glass.
struct Rule: View {
    var body: some View { Rectangle().fill(Palette.rule).frame(height: 0.75) }
}

/// The empty state: one target to choose a file.
struct DropZone: View {
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "doc.badge.plus").font(.system(size: 26, weight: .regular))
                .foregroundColor(Palette.accent).frame(width: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text("Select IPA").font(.headline).foregroundColor(Palette.ink)
                Text("Choose a decrypted .ipa file").font(.subheadline).foregroundColor(Palette.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(Palette.secondary)
        }
        .padding(.horizontal, 20).padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .glass()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// A short verified fact with a symbol, so it doesn't rely on colour.
struct Fact: View {
    let icon: String
    let text: String
    var body: some View {
        Label(text, systemImage: icon).font(.footnote.weight(.medium)).foregroundColor(Palette.secondary)
    }
}

/// The live log, collapsed until asked for.
struct LogDisclosure: View {
    let lines: [String]
    @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.22)) { open.toggle() } } label: {
                HStack {
                    Text(open ? "Hide log" : "Show log").font(.footnote.weight(.semibold)).foregroundColor(Palette.secondary)
                    Spacer()
                    Text("\(lines.count) lines").font(.caption.monospacedDigit()).foregroundColor(Palette.secondary)
                }
                .frame(minHeight: 32).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            if open { Console(lines: lines) }
        }
    }
}

struct FileRow: View {
    let file: URL
    let canChange: Bool
    let change: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc").font(.body).foregroundColor(Palette.secondary).accessibilityHidden(true)
            Text(file.lastPathComponent).font(.system(.footnote, design: .monospaced)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if canChange {
                Button("Change", action: change).font(.footnote.weight(.semibold)).foregroundColor(Palette.ink)
                    .frame(minHeight: 32)
            }
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 36)
    }
}

struct AppTitle: View {
    let report: Report
    var status: String?
    init(report: Report, status: String? = nil) { self.report = report; self.status = status ?? report.status }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(report.name ?? "App").font(.title2.weight(.semibold)).tracking(-0.3)
                Text(report.version ?? "").font(.subheadline.monospacedDigit()).foregroundColor(Palette.secondary)
            }
            Spacer()
            if let status, status != "Not tested" { StatusChip(text: status) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What Zircon will do to this build, as label–value rows. The last row opens the framework picker.
struct Facts: View {
    let report: Report
    let adds: [String]
    let custom: Bool
    let choose: () -> Void
    private var rows: [(String, String)] {
        var out: [(String, String)] = []
        if let id = report.bundle_id { out.append(("Bundle ID", id)) }
        if let min = report.minimum_ios { out.append(("Original requirement", "iOS \(min)")) }
        let selection = custom ? "Custom" : report.mode == "profile" ? "Profile" : "Recommended"
        out.append(("Selection", selection))
        return out
    }
    private var addsText: String { adds.isEmpty ? "None" : "\(adds.count) selected" }
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                if i > 0 { Rule() }
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(row.0).font(.subheadline).foregroundColor(Palette.secondary)
                    Spacer(minLength: 8)
                    Text(row.1).font(.subheadline.monospacedDigit()).multilineTextAlignment(.trailing)
                        .lineLimit(2).truncationMode(.middle)
                        .contextMenu { Button { UIPasteboard.general.string = row.1 } label: { Label("Copy", systemImage: "doc.on.doc") } }
                }
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
            Rule()
            Button(action: choose) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text("Components").font(.subheadline).foregroundColor(Palette.secondary)
                    Spacer(minLength: 8)
                    Text(addsText).font(.subheadline).multilineTextAlignment(.trailing).foregroundColor(Palette.ink)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Palette.secondary)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Choose the compatibility components to add")
        }
    }
}

/// Every framework this install ships, with how many of the app's imports it replaces.
struct FrameworkPicker: View {
    let report: Report
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    private var footer: String {
        report.mode == "profile" ? "Changes apply to the next patch and replace this app's profile."
            : "Changes apply at once and are remembered for this app."
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(report.available ?? []) { fw in
                        Button { session.toggle(fw.name) } label: { row(fw) }
                            .buttonStyle(.plain)
                    }
                } footer: {
                    Text(footer)
                }
                .themedRow()
                if session.isCustom, !session.detected.isEmpty {
                    Section {
                        Button("Use recommended selection") { withAnimation { session.resetFrameworks() } }
                    }
                    .themedRow()
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .navigationTitle("Components")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func row(_ fw: Report.Framework) -> some View {
        let on = session.chosen.contains(fw.name)
        let matches = fw.matches ?? 0
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundColor(on ? Palette.accent : Palette.secondary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(fw.shortName).font(.body.weight(.semibold))
                    if session.detected.contains(fw.name) {
                        Text("Recommended").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                            .foregroundColor(Palette.accent)
                            .background(Capsule().fill(Palette.accent.opacity(0.12)))
                    }
                }
                if let about = fw.about, !about.isEmpty {
                    Text(about).font(.footnote).foregroundColor(Palette.secondary)
                }
                Text(matches == 0 ? "No matching imports" : "Replaces \(matches) import\(matches == 1 ? "" : "s")")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(matches == 0 ? Palette.secondary : Palette.ink)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

struct UnsupportedCard: View {
    let report: Report
    let pickAnother: () -> Void
    @State private var copied = false
    var body: some View {
        Card {
            AppTitle(report: report)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "minus.circle").foregroundColor(Palette.secondary)
                Text(report.reason ?? "Not supported.").font(.callout).foregroundColor(Palette.secondary)
            }
            SecondaryButton(copied ? "Report copied" : "Copy report") {
                let text = report.summary + "\nPhone: \(Device.model), iOS \(UIDevice.current.systemVersion)"
                UIPasteboard.general.string = text
                withAnimation { copied = UIPasteboard.general.string == text }
            }
            PrimaryButton("Select another IPA", action: pickAnother)
        }
    }
}

struct FailureCard: View {
    let failure: Failure
    let steps: [Step]
    let debugMode: Bool
    let pickAnother: () -> Void
    let retry: () -> Void

    var body: some View {
        Card {
            if steps.contains(where: { $0.status != .waiting }) { StepList(steps: steps) ; Rule() }
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Palette.bad).font(.title3)
                Text(failure.message).font(.callout).textSelection(.enabled)
            }
            if debugMode, let detail = failure.detail {
                Console(lines: detail.components(separatedBy: "\n"))
            }
            if let log = failure.log {
                if debugMode {
                    NavigationLink(destination: LogView(url: log)) {
                        Text("Open full log").font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundColor(Palette.ink)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.surface2.opacity(0.85)))
                    }
                    .buttonStyle(PressStyle())
                }
            }
            PrimaryButton("Try again", icon: "arrow.clockwise", action: retry)
            SecondaryButton("Select another IPA", action: pickAnother)
            ReportLink()
        }
    }
}

struct ReportLink: View {
    var body: some View {
        Link("Report on GitHub", destination: URL(string: "https://github.com/ra5i/Zircon/issues/new")!)
            .font(.footnote.weight(.semibold))
            .foregroundColor(Palette.ink)
            .frame(minHeight: 44)
    }
}

struct IPAPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types = [UTType(filenameExtension: "ipa") ?? .data]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }
    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}
