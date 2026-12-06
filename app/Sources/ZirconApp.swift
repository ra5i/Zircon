import SwiftUI
import UniformTypeIdentifiers

@main
struct ZirconApp: App {
    @StateObject private var session = Session()
    var body: some Scene {
        WindowGroup { RootView().environmentObject(session).tint(Palette.ink) }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            PatcherView()
                .tabItem { Label("Patcher", systemImage: "hammer") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}

struct PatcherView: View {
    @EnvironmentObject var session: Session
    @AppStorage("debugMode") private var debugMode = false
    @State private var picking = false
    @State private var sharing: SharedFile?

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header.reveal(0)
                    if let file = session.file {
                        FileCard(file: file).transition(.move(edge: .top).combined(with: .opacity))
                    }
                    content
                        .id(session.state.key)
                        .transition(.asymmetric(insertion: .offset(y: 24).combined(with: .opacity),
                                                removal: .opacity))
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .animation(.spring(response: 0.5, dampingFraction: 0.86), value: session.state.key)
                .animation(.spring(response: 0.5, dampingFraction: 0.86), value: session.file)
            }
            .background(Backdrop())
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $picking) {
            IPAPicker { url in session.choose(url) }
        }
        .sheet(item: $sharing) { ShareSheet(items: [$0.url]) }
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
        HStack(spacing: 12) {
            Mark(busy: session.isBusy).frame(width: 34, height: 34)
            Text("Zircon").font(.system(size: 30, weight: .bold)).tracking(-0.8)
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
                VStack(alignment: .leading, spacing: 4) {
                    Text("Select a decrypted IPA.").font(.headline)
                    Text("The original file is never changed.").font(.subheadline).foregroundColor(Palette.secondary)
                }
                PrimaryButton("Select IPA", icon: "doc.badge.plus") { picking = true }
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
                AppTitle(report: report)
                PrimaryButton("Patch", icon: "wand.and.stars") { session.requestPatch() }
                SecondaryButton("Select another IPA") { picking = true }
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
                Divider().overlay(Palette.rule)
                HStack(spacing: 14) {
                    SuccessBadge().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Patched").font(.headline)
                        Text(done.output.lastPathComponent).font(.system(.footnote, design: .monospaced))
                            .foregroundColor(Palette.secondary).textSelection(.enabled).lineLimit(2)
                    }
                }
                Text(done.status).font(.footnote).foregroundColor(Palette.secondary)
                PrimaryButton("Install with TrollStore", icon: "square.and.arrow.up") {
                    sharing = SharedFile(url: done.output)
                }
                SecondaryButton("Select another IPA") { picking = true }
            }
        case .stopped(let report):
            Card {
                AppTitle(report: report)
                Text("Stopped. No copy was saved.").foregroundColor(Palette.secondary)
                PrimaryButton("Patch", icon: "wand.and.stars") { session.requestPatch() }
                SecondaryButton("Select another IPA") { picking = true }
            }
        case .failed(let failure):
            FailureCard(failure: failure, steps: session.steps, debugMode: debugMode) { picking = true }
        }
    }
}

struct SharedFile: Identifiable { let url: URL; var id: String { url.path } }

struct FileCard: View {
    let file: URL
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "shippingbox").font(.title3).foregroundColor(Palette.secondary).accessibilityHidden(true)
            Text(file.lastPathComponent).font(.system(.callout, design: .monospaced)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.rule))
    }
}

struct AppTitle: View {
    let report: Report
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(report.name ?? "App") \(report.version ?? "")").font(.title3.weight(.semibold))
            if let status = report.status { StatusChip(text: status) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct UnsupportedCard: View {
    let report: Report
    let pickAnother: () -> Void
    @State private var copied = false
    var body: some View {
        Card {
            Text("\(report.name ?? "App") \(report.version ?? "")").font(.title3.weight(.semibold))
            Text(report.reason ?? "Not supported.").foregroundColor(Palette.secondary)
            SecondaryButton(copied ? "Report copied" : "Copy report") {
                let text = report.summary + "\nPhone: \(Device.model), iOS \(UIDevice.current.systemVersion)"
                UIPasteboard.general.string = text
                withAnimation { copied = UIPasteboard.general.string == text }
            }
            SecondaryButton("Select another IPA", action: pickAnother)
        }
    }
}

struct FailureCard: View {
    let failure: Failure
    let steps: [Step]
    let debugMode: Bool
    let pickAnother: () -> Void
    @State private var sharing: SharedFile?

    var body: some View {
        Card {
            if steps.contains(where: { $0.status != .waiting }) { StepList(steps: steps) }
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Palette.bad).font(.title3)
                Text(failure.message).font(.callout).textSelection(.enabled)
            }
            if debugMode, let detail = failure.detail {
                Console(lines: detail.components(separatedBy: "\n"))
            }
            if debugMode, let log = failure.log {
                NavigationLink(destination: LogView(url: log)) {
                    Label("Open full log", systemImage: "doc.text.magnifyingglass")
                        .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(PressStyle())
                .foregroundColor(Palette.ink)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.rule))
            } else if !debugMode {
                Text("Turn on Debug mode in Settings to see the full log.")
                    .font(.footnote).foregroundColor(Palette.secondary)
            }
            PrimaryButton("Select IPA", icon: "doc.badge.plus", action: pickAnother)
            ReportLink()
        }
        .onAppear { UINotificationFeedbackGenerator().notificationOccurred(.error) }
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

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
