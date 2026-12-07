import SwiftUI

/// A patched IPA in Documents/Zircon.
struct Copy: Identifiable, Hashable {
    let url: URL
    let size: Int64
    let date: Date
    var id: URL { url }

    /// "Instagram_457.1.0_ZIRCON.ipa" → ("Instagram", "457.1.0").
    var title: (name: String, version: String?) {
        var stem = url.deletingPathExtension().lastPathComponent
        for tag in ["_ZIRCON", "_zircon"] where stem.contains(tag) {
            stem = stem.replacingOccurrences(of: tag, with: "")
        }
        let parts = stem.split(separator: "_", maxSplits: 1).map(String.init)
        if parts.count == 2, parts[1].first?.isNumber == true { return (parts[0], parts[1]) }
        return (stem, nil)
    }
}

enum Storage {
    private static let bytes: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false   // "0 KB", not "Zero KB"
        return f
    }()

    static func size(_ count: Int64) -> String { bytes.string(fromByteCount: count) }

    static func copies(in folder: URL) -> [Copy] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                  options: [.skipsHiddenFiles])) ?? []
        // Only Zircon's own copies (every name it writes has "_ZIRCON"), so an original IPA dropped into
        // this folder is never listed or deleted.
        return urls.filter { $0.pathExtension.lowercased() == "ipa" && $0.lastPathComponent.contains("_ZIRCON") }
            .compactMap { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return Copy(url: url, size: Int64(values?.fileSize ?? 0), date: values?.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
    }

    /// Leftovers Zircon itself made: work folders and partial copies of interrupted runs in the output
    /// folder, and the combined log export. Zircon runs without a sandbox, so the system's temporary,
    /// caches and Inbox folders are shared with other apps: nothing outside these names is touched.
    static func cacheItems(output: URL) -> [URL] {
        let fm = FileManager.default
        let inOutput = (try? fm.contentsOfDirectory(at: output, includingPropertiesForKeys: nil)) ?? []
        var items = inOutput.filter {
            let name = $0.lastPathComponent
            return name.hasPrefix(".zircon-work") || (name.hasPrefix(".") && name.hasSuffix(".partial"))
        }
        let export = fm.temporaryDirectory.appendingPathComponent("Zircon logs.txt")
        if fm.fileExists(atPath: export.path) { items.append(export) }
        return items
    }

    static func allocated(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isDirectoryKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if values.isDirectory != true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        while let item = walker?.nextObject() as? URL {
            let v = try? item.resourceValues(forKeys: keys)
            total += Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
        }
        return total
    }
}

/// The Copies tab: every patched IPA, newest first. Tap one to share or install it.
struct CopiesView: View {
    @EnvironmentObject var session: Session
    let openPatcher: () -> Void

    @State private var copies: [Copy] = []
    @State private var confirmDeleteAll = false
    @State private var pending: Copy?
    @State private var toast: String?

    private var total: Int64 { copies.reduce(0) { $0 + $1.size } }

    var body: some View {
        NavigationView {
            List {
                Section { summary }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                if copies.isEmpty {
                    Section { empty }
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(copies) { copy in
                            Button { Feedback.tap(); Share.present([copy.url]) } label: { CopyRow(copy: copy) }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { pending = copy } label: { Label("Delete", systemImage: "trash") }
                                    Button { Share.saveToFiles([copy.url]) } label: { Label("Save", systemImage: "folder") }
                                        .tint(.blue)
                                }
                                .contextMenu { menu(for: copy) }
                        }
                    }
                    .themedRow()
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .navigationTitle("Copies")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            UIPasteboard.general.string = session.outputFolder.path
                            show("Path copied")
                        } label: { Label("Copy folder path", systemImage: "doc.on.doc") }
                        Divider()
                        Button(role: .destructive) { confirmDeleteAll = true } label: {
                            Label("Delete all copies", systemImage: "trash")
                        }
                        .disabled(copies.isEmpty)
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("More")
                }
            }
            .confirmationDialog("Delete all \(copies.count) copies?", isPresented: $confirmDeleteAll,
                                titleVisibility: .visible) {
                Button("Delete \(Storage.size(total))", role: .destructive) { delete(copies) }
            } message: { Text("This can't be undone.") }
            .confirmationDialog("Delete \(pending?.url.lastPathComponent ?? "copy")?",
                                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let pending { delete([pending]) } }
            } message: { Text("This can't be undone.") }
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast).font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glass(radius: 22)
                        .padding(.bottom, 84)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .refreshable { load() }
            .safeAreaInset(edge: .bottom) {
                StorageBar(copies: total)
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .navigationViewStyle(.stack)
        .onAppear(perform: load)
        .onChange(of: session.state.key) { _ in load() }
    }

    private var summary: some View {
        Text(copies.isEmpty ? "" : "\(copies.count) \(copies.count == 1 ? "copy" : "copies") · \(Storage.size(total))")
            .font(.subheadline.monospacedDigit()).foregroundColor(Palette.secondary)
            .numericTransition()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray").font(.system(size: 30, weight: .light)).foregroundColor(Palette.secondary)
            Text("No copies yet").font(.headline)
            Text("Patched IPAs appear here.").font(.subheadline).foregroundColor(Palette.secondary)
            Button("Patch an IPA", action: openPatcher)
                .font(.subheadline.weight(.semibold)).foregroundColor(Palette.accent).frame(minHeight: 40)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    @ViewBuilder private func menu(for copy: Copy) -> some View {
        Button { Share.present([copy.url]) } label: { Label("Install with TrollStore", systemImage: "square.and.arrow.up") }
        Button { Share.saveToFiles([copy.url]) } label: { Label("Save to Files", systemImage: "folder") }
        Button { UIPasteboard.general.string = copy.url.path; show("Path copied") } label: {
            Label("Copy path", systemImage: "doc.on.doc")
        }
        Divider()
        Button(role: .destructive) { pending = copy } label: { Label("Delete", systemImage: "trash") }
    }

    private func load() {
        let folder = session.outputFolder
        withAnimation { copies = Storage.copies(in: folder) }
    }

    private func delete(_ items: [Copy]) {
        let freed = items.reduce(0) { $0 + $1.size }
        items.forEach { try? FileManager.default.removeItem(at: $0.url) }
        Feedback.removed()
        load()
        show(items.count == 1 ? "Deleted · \(Storage.size(freed))" : "Deleted \(items.count) copies · \(Storage.size(freed))")
    }

    private func show(_ text: String) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == text { withAnimation(.easeOut(duration: 0.25)) { toast = nil } }
        }
    }
}

private struct CopyRow: View {
    let copy: Copy
    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.accent.opacity(0.14))
                Image(systemName: "doc.zipper").font(.system(size: 18, weight: .medium)).foregroundColor(Palette.accent)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(copy.title.name).font(.body.weight(.semibold)).foregroundColor(Palette.ink).lineLimit(1)
                    if let version = copy.title.version {
                        Text(version).font(.footnote.monospacedDigit()).foregroundColor(Palette.secondary).lineLimit(1)
                    }
                }
                Text("\(Storage.size(copy.size)) · \(Self.relative.localizedString(for: copy.date, relativeTo: Date()))")
                    .font(.caption.monospacedDigit()).foregroundColor(Palette.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the share sheet to install with TrollStore")
    }
}

extension View {
    /// Digits roll to their new value where the system supports it (iOS 16).
    @ViewBuilder func numericTransition() -> some View {
        if #available(iOS 16.0, *) { contentTransition(.numericText()) } else { self }
    }
}

/// Floating summary of the phone's storage: what copies take, what else is used, and what is free.
struct StorageBar: View {
    let copies: Int64
    @State private var total: Int64 = 0
    @State private var free: Int64 = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("iPhone storage").font(.subheadline.weight(.semibold))
                Spacer()
                Text(total > 0 ? "\(Storage.size(free)) free of \(Storage.size(total))" : "")
                    .font(.footnote.monospacedDigit()).foregroundColor(Palette.secondary)
            }
            GeometryReader { geo in
                let w = geo.size.width
                let used = total > 0 ? CGFloat(total - free) / CGFloat(total) : 0
                let mine = total > 0 ? max(CGFloat(copies) / CGFloat(total), copies > 0 ? 0.008 : 0) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.rule)
                    Capsule().fill(Palette.secondary.opacity(0.55)).frame(width: w * used)
                    Capsule().fill(Palette.accent).frame(width: w * min(mine, used))
                }
            }
            .frame(height: 8)
            HStack(spacing: 14) {
                Legend(color: Palette.accent, text: "Copies \(Storage.size(copies))")
                Legend(color: Palette.secondary.opacity(0.55), text: "Other")
                Legend(color: Palette.rule, text: "Free")
            }
        }
        .padding(14)
        .glass(radius: 18)
        .onAppear(perform: measure)
        .onChange(of: copies) { _ in measure() }
        .accessibilityElement(children: .combine)
    }

    private func measure() {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let v = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        withAnimation(.easeOut(duration: 0.3)) {
            total = Int64(v?.volumeTotalCapacity ?? 0)
            free = v?.volumeAvailableCapacityForImportantUsage ?? 0
        }
    }
}

private struct Legend: View {
    let color: Color
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.caption).foregroundColor(Palette.secondary)
        }
    }
}
