import SwiftUI
import UniformTypeIdentifiers

@main
struct ZirconApp: App {
    @StateObject private var session = Session()
    var body: some Scene {
        WindowGroup { MainView().environmentObject(session).tint(Palette.ink) }
    }
}

enum Palette {
    static let ink = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.97, alpha: 1) : UIColor(red: 0.067, green: 0.071, blue: 0.078, alpha: 1) })
    static let paper = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.067, green: 0.071, blue: 0.078, alpha: 1) : UIColor(red: 0.969, green: 0.969, blue: 0.961, alpha: 1) })
    static let surface = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.13, green: 0.135, blue: 0.145, alpha: 1) : .white })
    static let secondary = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.68, alpha: 1) : UIColor(red: 0.30, green: 0.31, blue: 0.33, alpha: 1) })
    static let rule = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.25, alpha: 1) : UIColor(red: 0.847, green: 0.855, blue: 0.867, alpha: 1) })
}

struct MainView: View {
    @EnvironmentObject var session: Session
    @State private var picking = false
    @State private var sharing: SharedFile?

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let file = session.file { FileCard(file: file) }
                    content
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.paper.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $picking) {
            IPAPicker { url in session.choose(url) }
        }
        .sheet(item: $sharing) { ShareSheet(url: $0.url) }
        .confirmationDialog(conflictTitle, isPresented: Binding(get: { session.conflict != nil },
                                                               set: { if !$0 { session.conflict = nil } }),
                            titleVisibility: .visible) {
            if let existing = session.conflict {
                Button("Save as \(session.freeName(near: existing).lastPathComponent)") {
                    session.patch(to: session.freeName(near: existing), replace: false)
                }
                Button("Replace existing copy", role: .destructive) { session.patch(to: existing, replace: true) }
                Button("Cancel", role: .cancel) { session.conflict = nil }
            }
        }
    }

    private var conflictTitle: String {
        "\(session.conflict?.lastPathComponent ?? "This copy") already exists"
    }

    private var header: some View {
        HStack(spacing: 10) {
            Mark().frame(width: 28, height: 28)
            Text("Zircon").font(.title2.weight(.semibold))
            Spacer()
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var content: some View {
        switch session.state {
        case .empty:
            Card {
                Text("Make a patched copy of your own decrypted IPA.")
                    .font(.headline)
                Text("Zircon checks the exact app build against its profiles, then writes a separate copy with the compatibility components it needs. Your original file stays as it is.")
                    .foregroundColor(Palette.secondary)
                PrimaryButton("Choose IPA") { picking = true }
                Text("Copies are saved in \(displayPath(session.outputFolder)).")
                    .font(.footnote).foregroundColor(Palette.secondary)
            }
        case .reading:
            Card { PhaseRow(title: "Reading app", state: .active) }
        case .ready(let report):
            MatchCard(report: report)
            Card {
                Text("Save to").font(.footnote.weight(.semibold)).foregroundColor(Palette.secondary)
                Text(displayPath(session.defaultOutput(for: session.file!)))
                    .font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                PrimaryButton("Patch copy") { session.requestPatch() }
                SecondaryButton("Choose another IPA") { picking = true }
            }
        case .unsupported(let report):
            UnsupportedCard(report: report)
            Card { SecondaryButton("Choose another IPA") { picking = true } }
        case .patching(let phase):
            Card {
                ForEach(Session.phases, id: \.self) { name in
                    PhaseRow(title: name, state: phaseState(name, current: phase))
                }
                SecondaryButton("Stop") { session.cancel() }
            }
        case .finished(let done):
            Card {
                Text("Copy created").font(.headline)
                Text(done.output.lastPathComponent).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Detail(label: "Saved in", value: displayPath(done.output.deletingLastPathComponent()))
                Detail(label: "Profile", value: "\(done.profileID) · \(done.status)")
                Detail(label: "Components", value: done.components.map { "\($0.name) \($0.version)" }.joined(separator: "\n"))
                Text("Open the copy with TrollStore to install it. Zircon hasn't installed anything.")
                    .font(.footnote).foregroundColor(Palette.secondary)
                PrimaryButton("Share copy…") { sharing = SharedFile(url: done.output) }
                SecondaryButton("Choose another IPA") { picking = true }
            }
        case .stopped(let report):
            MatchCard(report: report)
            Card {
                Text("Stopped. The original IPA is untouched and no copy was saved.").font(.body)
                PrimaryButton("Patch copy") { session.requestPatch() }
                SecondaryButton("Choose another IPA") { picking = true }
            }
        case .failed(let message):
            Card {
                Text(message).font(.body)
                PrimaryButton("Choose IPA") { picking = true }
                ReportLink()
            }
        }
    }

    private func phaseState(_ name: String, current: String) -> PhaseRow.Mark {
        guard let i = Session.phases.firstIndex(of: name), let c = Session.phases.firstIndex(of: current) else { return .waiting }
        return i < c ? .done : (i == c ? .active : .waiting)
    }
}

func displayPath(_ url: URL) -> String {
    let path = url.standardizedFileURL.path
    for home in [NSHomeDirectory(), "/private/var/mobile", "/var/mobile"] {
        let home = URL(fileURLWithPath: home).standardizedFileURL.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
    }
    return path
}

struct SharedFile: Identifiable { let url: URL; var id: String { url.path } }

struct FileCard: View {
    let file: URL
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc").font(.title3).foregroundColor(Palette.secondary).accessibilityHidden(true)
            Text(file.lastPathComponent).font(.system(.body, design: .monospaced)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.rule))
    }
}

struct MatchCard: View {
    let report: Report
    var body: some View {
        Card {
            Text("\(report.name ?? "App") \(report.version ?? "")").font(.headline)
            Detail(label: "Build", value: report.build ?? "unknown")
            Detail(label: "Profile", value: report.profile_id ?? "")
            Detail(label: "Target iOS", value: report.record?.target_ios ?? "unknown")
            Detail(label: "Result so far", value: report.status ?? "Profile available")
            ForEach(Array((report.record?.results ?? []).enumerated()), id: \.offset) { _, r in
                Text("\(r.detail). \(r.device == "not recorded" ? "Phone model not recorded" : r.device), iOS \(r.ios), \(r.date), \(r.source).")
                    .font(.footnote).foregroundColor(Palette.secondary)
            }
            Detail(label: "Components", value: (report.components ?? []).joined(separator: "\n"))
            ForEach(Array((report.record?.issues ?? []).enumerated()), id: \.offset) { _, issue in
                Text("\(issue.link == nil ? "Note" : "Known issue"): \(issue.text)").font(.footnote)
            }
        }
    }
}

struct UnsupportedCard: View {
    let report: Report
    @State private var copied = false
    var body: some View {
        Card {
            Text("Zircon can't patch this build yet").font(.headline)
            Text(report.reason ?? "").foregroundColor(Palette.secondary)
            Detail(label: "App", value: "\(report.name ?? "unknown") \(report.version ?? "") (\(report.build ?? "?"))")
            Detail(label: "Bundle", value: report.bundle_id ?? "unknown")
            Detail(label: "Minimum iOS", value: report.minimum_ios ?? "unknown")
            Text("Copy the report and open an issue so the build can be looked at. It contains no file paths or account details.")
                .font(.footnote).foregroundColor(Palette.secondary)
            SecondaryButton(copied ? "Report copied" : "Copy report") {
                let text = report.summary + "\nPhone: iOS \(UIDevice.current.systemVersion)"
                UIPasteboard.general.string = text
                copied = UIPasteboard.general.string == text
            }
            .accessibilityHint("Copies build details for an issue report")
            ReportLink()
        }
    }
}

struct ReportLink: View {
    var body: some View {
        Link("Open an issue on GitHub", destination: URL(string: "https://github.com/ra5i/Zircon/issues/new")!)
            .font(.footnote.weight(.semibold))
            .foregroundColor(Palette.ink)
            .frame(minHeight: 44)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.rule))
    }
}

struct Detail: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote.weight(.semibold)).foregroundColor(Palette.secondary)
            Text(value).font(.body.monospacedDigit()).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PhaseRow: View {
    enum Mark { case waiting, active, done }
    let title: String
    let state: Mark
    var body: some View {
        HStack(spacing: 10) {
            Group {
                switch state {
                case .done: Image(systemName: "checkmark")
                case .active: ProgressView()
                case .waiting: Image(systemName: "circle").foregroundColor(Palette.rule)
                }
            }
            .frame(width: 22)
            Text(title).foregroundColor(state == .waiting ? Palette.secondary : Palette.ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(state == .done ? "done" : state == .active ? "in progress" : "waiting")
    }
}

struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
        }
        .foregroundColor(Palette.paper)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.ink))
    }
}

struct SecondaryButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity, minHeight: 44) }
            .foregroundColor(Palette.ink)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.rule))
    }
}

/// The Zircon mark (assets/brand/mark.svg): a block cut on a slant, the right piece raised,
/// so the line through it no longer lines up.
struct Mark: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 24
            func poly(_ pts: [(CGFloat, CGFloat)]) -> Path {
                var p = Path()
                p.addLines(pts.map { CGPoint(x: $0.0 * s, y: $0.1 * s) })
                p.closeSubpath()
                return p
            }
            var shape = poly([(2.5, 5.5), (13.4, 5.5), (9.6, 20.5), (2.5, 20.5)])
            shape.addPath(poly([(2.5, 12.4), (2.5, 14.4), (11.0, 14.4), (11.5, 12.4)]))
            shape.addPath(poly([(15.4, 3.5), (21.5, 3.5), (21.5, 18.5), (11.6, 18.5)]))
            shape.addPath(poly([(13.4, 9.4), (12.9, 11.4), (21.5, 11.4), (21.5, 9.4)]))
            ctx.fill(shape, with: .color(Palette.ink), style: FillStyle(eoFill: true))
        }
        .accessibilityHidden(true)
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

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
