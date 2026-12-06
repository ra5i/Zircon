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
    @State private var cache: Int64 = 0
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
                                    Button(role: .destructive) { delete([copy]) } label: { Label("Delete", systemImage: "trash") }
                                    Button { Share.saveToFiles([copy.url]) } label: { Label("Save", systemImage: "folder") }
                                        .tint(.blue)
                                }
                                .contextMenu { menu(for: copy) }
                        }
                    } header: {
                        Text("Patched IPAs")
                    } footer: {
                        Text("Tap a copy to install it with TrollStore or share it.")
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
                        Button { clearCache() } label: {
                            Label("Clear cache (\(Storage.size(cache)))", systemImage: "sparkles")
                        }
                        .disabled(cache == 0 || session.isBusy)
                        Button { Share.openInFiles(session.outputFolder) } label: {
                            Label("Show in Files", systemImage: "folder")
                        }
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
            } message: {
                Text("Patched IPAs only. Your original IPAs aren't touched.")
            }
            .confirmationDialog("Delete \(pending?.url.lastPathComponent ?? "copy")?",
                                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let pending { delete([pending]) } }
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast).font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glass(radius: 22)
                        .padding(.bottom, 14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .refreshable { load() }
        }
        .navigationViewStyle(.stack)
        .onAppear(perform: load)
        .onChange(of: session.state.key) { _ in load() }
    }

    private var summary: some View {
        HStack(spacing: 0) {
            Stat(value: "\(copies.count)", label: copies.count == 1 ? "Copy" : "Copies")
            Rectangle().fill(Palette.rule).frame(width: 0.75, height: 34)
            Stat(value: Storage.size(total), label: "Used")
            Rectangle().fill(Palette.rule).frame(width: 0.75, height: 34)
            Button { clearCache() } label: { Stat(value: Storage.size(cache), label: "Cache", action: cache > 0) }
                .buttonStyle(PressStyle())
                .disabled(cache == 0 || session.isBusy)
                .accessibilityHint("Clears the cache")
        }
        .padding(.vertical, 14)
        // Flat, not .glass(): a list row clips the glass shadow into a visible box.
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.surface.opacity(0.75)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.rule, lineWidth: 0.75))
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.zipper").font(.system(size: 34, weight: .light)).foregroundColor(Palette.secondary)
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
        Button { UIPasteboard.general.string = copy.url.lastPathComponent; show("Name copied") } label: {
            Label("Copy name", systemImage: "doc.on.doc")
        }
        Divider()
        Button(role: .destructive) { pending = copy } label: { Label("Delete", systemImage: "trash") }
    }

    private func load() {
        let folder = session.outputFolder
        withAnimation { copies = Storage.copies(in: folder) }
        Task.detached(priority: .utility) {
            let bytes = Storage.cacheItems(output: folder).reduce(Int64(0)) { $0 + Storage.allocated($1) }
            await MainActor.run { withAnimation { cache = bytes } }
        }
    }

    private func delete(_ items: [Copy]) {
        let freed = items.reduce(0) { $0 + $1.size }
        items.forEach { try? FileManager.default.removeItem(at: $0.url) }
        Feedback.removed()
        load()
        show(items.count == 1 ? "Deleted · \(Storage.size(freed))" : "Deleted \(items.count) copies · \(Storage.size(freed))")
    }

    private func clearCache() {
        guard !session.isBusy else { return }
        let folder = session.outputFolder
        Task.detached(priority: .userInitiated) {
            var freed: Int64 = 0
            for item in Storage.cacheItems(output: folder) {
                let bytes = Storage.allocated(item)
                if (try? FileManager.default.removeItem(at: item)) != nil { freed += bytes }
            }
            let cleared = freed
            await MainActor.run {
                Feedback.removed()
                load()
                show(cleared > 0 ? "Cleared \(Storage.size(cleared))" : "Cache is empty")
            }
        }
    }

    private func show(_ text: String) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == text { withAnimation(.easeOut(duration: 0.25)) { toast = nil } }
        }
    }
}

private struct Stat: View {
    let value: String
    let label: String
    var action = false
    var body: some View {
        VStack(spacing: 3) {
            Text(value).font(.headline.monospacedDigit()).foregroundColor(Palette.ink).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 3) {
                Text(label)
                if action { Image(systemName: "sparkles").imageScale(.small) }
            }
            .font(.caption).foregroundColor(action ? Palette.accent : Palette.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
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
            Spacer(minLength: 8)
            Image(systemName: "square.and.arrow.up").font(.footnote.weight(.semibold)).foregroundColor(Palette.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shares the copy")
    }
}
