import SwiftUI
import UniformTypeIdentifiers

@main
struct ZirconApp: App {
    @StateObject private var session = Session()
    var body: some Scene {
        WindowGroup { RootView().environmentObject(session) }
    }
}

struct RootView: View {
    @EnvironmentObject var session: Session
    @AppStorage("theme") private var themeID = Theme.paper.id
    @State private var tab = Tab.patcher

    enum Tab: Hashable { case patcher, copies, settings }

    var body: some View {
        // Palette reads Theme.current, so set it before any child body runs; `.id` rebuilds the tree
        // with the new colours while `tab` (held here) keeps the user on the same tab.
        let _ = Theme.select(themeID)
        TabView(selection: $tab) {
            PatcherView()
                .tabItem { Label("Patcher", systemImage: "hammer") }
                .tag(Tab.patcher)
            CopiesView { tab = .patcher }
                .tabItem { Label("Copies", systemImage: "doc.zipper") }
                .badge(session.newCopies)
                .tag(Tab.copies)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .tint(Palette.accent)
        .id(themeID)
        .onAppear { Theme.applyStyle() }
        .onChange(of: tab) { new in
            Feedback.tap()
            if new == .copies { session.newCopies = 0 }
        }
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
                    header.reveal(0).padding(.bottom, 10)
                    if let file = session.file {
                        FileRow(file: file, canChange: !session.isBusy) { picking = true }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    content
                        .id(session.state.key)
                        .transition(.asymmetric(insertion: .offset(y: 18).combined(with: .opacity),
                                                removal: .opacity))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .animation(.spring(response: 0.5, dampingFraction: 0.88), value: session.state.key)
                .animation(.spring(response: 0.5, dampingFraction: 0.88), value: session.file)
            }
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

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Mark(busy: session.isBusy).frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("Zircon").font(.system(size: 26, weight: .bold)).tracking(-0.6)
                Text("Newer apps on iOS 16").font(.footnote).foregroundColor(Palette.secondary)
            }
            Spacer()
            Text(version).font(.caption.monospacedDigit()).foregroundColor(Palette.secondary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .overlay(Capsule().strokeBorder(Palette.rule, lineWidth: 0.75))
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
                HowItWorks()
            }
        case .reading:
            Card {
                HStack(spacing: 12) {
                    StepCircle(status: .active)
                    Text("Reading app").font(.body.weight(.semibold))
                }
                .frame(minHeight: 44)
            }
        case .ready(let report):
            Card {
                AppTitle(report: report, status: session.isCustom ? "Not tested" : report.status)
                Facts(report: report, adds: session.chosen, custom: session.isCustom) { choosingFrameworks = true }
                PrimaryButton(session.chosen.isEmpty ? "Choose a framework" : "Patch") {
                    if session.chosen.isEmpty { choosingFrameworks = true } else { session.requestPatch() }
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
                if debugMode { Console(lines: session.console) }
                SecondaryButton("Stop") { session.cancel() }
            }
        case .finished(let done):
            Card {
                StepList(steps: session.steps)
                Rule()
                HStack(spacing: 14) {
                    SuccessBadge().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Copy ready").font(.headline)
                        Text(done.output.lastPathComponent).font(.system(.footnote, design: .monospaced))
                            .foregroundColor(Palette.secondary).textSelection(.enabled).lineLimit(2)
                    }
                }
                if !done.status.isEmpty {
                    HStack(spacing: 8) {
                        StatusChip(text: done.status)
                        if done.status != "Compatible" {
                            Text("on a device with iOS 16").font(.footnote).foregroundColor(Palette.secondary)
                        }
                    }
                }
                PrimaryButton("Install with TrollStore", icon: "square.and.arrow.up") {
                    Share.present([done.output])
                }
                SecondaryButton("Show in Files") { Share.openInFiles(done.output.deletingLastPathComponent()) }
                Button("Patch another IPA") { picking = true }
                    .font(.subheadline.weight(.semibold)).foregroundColor(Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
        case .stopped(let report):
            Card {
                AppTitle(report: report)
                Text("Stopped. No copy was saved.").foregroundColor(Palette.secondary)
                PrimaryButton("Patch") { session.requestPatch() }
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

/// The empty state: one large target to choose a file.
struct DropZone: View {
    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Palette.accent).frame(width: 52, height: 52)
                Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundColor(Palette.onAccent)
            }
            VStack(spacing: 4) {
                Text("Select IPA").font(.headline).foregroundColor(Palette.ink)
                Text("A decrypted .ipa of an app you own.\nThe original file is never changed.")
                    .font(.subheadline).foregroundColor(Palette.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .glass()
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Palette.rule, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
            .padding(8))
        .contentShape(Rectangle())
    }
}

struct HowItWorks: View {
    private let steps = [("Select", "a decrypted IPA from Files."),
                         ("Patch", "it here. Every step is shown as it runs."),
                         ("Install", "the copy with TrollStore.")]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(String(format: "%02d", i + 1)).font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundColor(Palette.secondary)
                    (Text(step.0).fontWeight(.semibold) + Text(" " + step.1).foregroundColor(Palette.secondary))
                        .font(.subheadline)
                }
                .reveal(0.15 + Double(i) * 0.06)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.top, 6)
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
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glass(radius: 14)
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
            if let status { StatusChip(text: status) }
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
        if let min = report.minimum_ios { out.append(("Needs", "iOS \(min)")) }
        let mode = custom ? "Your choice" : report.mode == "profile" ? "Profile \(report.profile_id ?? "")" : "Automatic"
        out.append(("Mode", mode))
        return out
    }
    private var addsText: String {
        adds.isEmpty ? "None chosen" : adds.map { Report.Framework(name: $0, about: nil, matches: nil).shortName }
            .joined(separator: ", ")
    }
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                if i > 0 { Rule() }
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(row.0).font(.subheadline).foregroundColor(Palette.secondary)
                    Spacer(minLength: 8)
                    Text(row.1).font(.subheadline.monospacedDigit()).multilineTextAlignment(.trailing)
                }
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
            Rule()
            Button(action: choose) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text("Adds").font(.subheadline).foregroundColor(Palette.secondary)
                    Spacer(minLength: 8)
                    Text(addsText).font(.subheadline).multilineTextAlignment(.trailing).foregroundColor(Palette.ink)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Palette.secondary)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Choose the frameworks to add")
        }
    }
}

/// Every framework this install ships, with how many of the app's imports it replaces.
struct FrameworkPicker: View {
    let report: Report
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    private var footer: String {
        var text = "Zircon picks frameworks by what the app imports. Add more only when a copy crashes on a missing "
        text += "symbol: each framework you add replaces the system code for the imports it matches. "
        text += "Your choice is kept for \(report.bundle_id ?? "this app")."
        if report.mode == "profile" {
            text += " This build has a profile: a different choice patches it automatically instead, without the profile's edits."
        }
        return text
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
                        Button("Use Zircon's choice") { withAnimation { session.resetFrameworks() } }
                    }
                    .themedRow()
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .navigationTitle("Frameworks")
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
                        Text("Detected").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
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
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.rule, lineWidth: 0.75))
                    }
                    .buttonStyle(PressStyle())
                } else {
                    Text("The log is saved in Settings → Debug logs. Turn on Debug mode to see it here.")
                        .font(.footnote).foregroundColor(Palette.secondary)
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
