import SwiftUI

/// Checks the Zircon APT repo for newer Zircon Libraries (frameworks and app profiles, updated often)
/// and Zircon (this app and the patcher) packages. Updates are installed by Sileo or Zebra; this only
/// tells the user and opens their package manager.
@MainActor
final class Updates: ObservableObject {
    static let repo = URL(string: "https://ra5i.github.io/Zircon/Packages")!
    static let librariesPackage = "com.ra5i.zircon-libraries"
    static let appPackage = "com.ra5i.zircon"
    /// Checks on launch at most this often; "Check now" always checks.
    static let interval: TimeInterval = 6 * 3600

    @Published private(set) var installedLibraries: String?
    @Published private(set) var latestLibraries: String?
    @Published private(set) var latestApp: String?
    @Published private(set) var checking = false
    @Published private(set) var failed = false
    @Published private(set) var lastChecked: Date?

    let installedApp = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    private let engine: Engine
    private let defaults = UserDefaults.standard

    init(engine: Engine = .installed) {
        self.engine = engine
        installedLibraries = Updates.readInstalledLibraries(engine)
        latestLibraries = defaults.string(forKey: "updates.latestLibraries")
        latestApp = defaults.string(forKey: "updates.latestApp")
        lastChecked = defaults.object(forKey: "updates.lastChecked") as? Date
    }

    var enabled: Bool { defaults.object(forKey: "checkUpdates") as? Bool ?? true }
    var librariesMissing: Bool { installedLibraries == nil }
    var librariesUpdate: Bool {
        guard let latest = latestLibraries, let have = installedLibraries else { return false }
        return Updates.compare(latest, have) > 0
    }
    var appUpdate: Bool {
        guard let latest = latestApp else { return false }
        return Updates.compare(latest, installedApp) > 0
    }
    /// What the banner on the Patcher tab says, or nil when nothing needs the user.
    var notice: (title: String, detail: String, package: String)? {
        if librariesMissing {
            return ("Zircon Libraries is missing",
                    "Zircon needs it to patch apps. Install Zircon Libraries from the Zircon source.",
                    Updates.librariesPackage)
        }
        if librariesUpdate, let latest = latestLibraries {
            return ("Zircon Libraries \(latest) is available",
                    "You have \(installedLibraries ?? "?"). It adds support for more apps and fixes.",
                    Updates.librariesPackage)
        }
        if appUpdate, let latest = latestApp {
            return ("Zircon \(latest) is available", "You have \(installedApp).", Updates.appPackage)
        }
        return nil
    }

    func checkIfDue() {
        installedLibraries = Updates.readInstalledLibraries(engine)
        guard enabled else { return }
        if let last = lastChecked, Date().timeIntervalSince(last) < Updates.interval { return }
        Task { await check() }
    }

    func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        installedLibraries = Updates.readInstalledLibraries(engine)
        var request = URLRequest(url: Updates.repo, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Zircon/\(installedApp)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let packages = Updates.parse(String(decoding: data, as: UTF8.self), architecture: architecture)
            latestLibraries = packages[Updates.librariesPackage]
            latestApp = packages[Updates.appPackage]
            lastChecked = Date()
            failed = false
            defaults.set(latestLibraries, forKey: "updates.latestLibraries")
            defaults.set(latestApp, forKey: "updates.latestApp")
            defaults.set(lastChecked, forKey: "updates.lastChecked")
            if notice != nil { Feedback.tap() }
        } catch {
            failed = true
        }
    }

    /// Opens the package in Sileo, else Zebra, else the repo's web page for it.
    func open(_ package: String) {
        let urls = ["sileo://package/\(package)", "zbra://packages/\(package)",
                    "https://ra5i.github.io/Zircon/depiction/\(package).html"].compactMap(URL.init(string:))
        func next(_ i: Int) {
            guard i < urls.count else { return }
            UIApplication.shared.open(urls[i]) { ok in if !ok { next(i + 1) } }
        }
        next(0)
    }

    private var architecture: String {
        switch engine.flavor {
        case "rootful": return "iphoneos-arm"
        case "roothide": return "iphoneos-arm64e"
        default: return "iphoneos-arm64"
        }
    }

    static func readInstalledLibraries(_ engine: Engine) -> String? {
        guard let path = engine.locate(["/usr/share/zircon/LIBRARIES_VERSION", "/var/jb/usr/share/zircon/LIBRARIES_VERSION"]),
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }

    /// Newest version of each package for this architecture, from an APT Packages file.
    nonisolated static func parse(_ text: String, architecture: String) -> [String: String] {
        var newest: [String: String] = [:]
        for stanza in text.components(separatedBy: "\n\n") {
            var fields: [String: String] = [:]
            for line in stanza.split(separator: "\n") {
                guard let colon = line.firstIndex(of: ":") else { continue }
                fields[String(line[..<colon])] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            guard let name = fields["Package"], let version = fields["Version"],
                  fields["Architecture"] == architecture || fields["Architecture"] == "all" else { continue }
            if newest[name].map({ compare(version, $0) > 0 }) ?? true { newest[name] = version }
        }
        return newest
    }

    /// Compares dotted versions numerically: 0.0.10 is newer than 0.0.9.
    nonisolated static func compare(_ a: String, _ b: String) -> Int {
        let parts = { (s: String) in s.split(whereSeparator: { !$0.isNumber }).map { Int($0) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }
}

/// The banner on the Patcher tab when Zircon Libraries (or Zircon) has an update or is missing.
struct UpdateBanner: View {
    @EnvironmentObject var updates: Updates
    @State private var dismissed: String?

    var body: some View {
        if let notice = updates.notice, dismissed != notice.title {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: updates.librariesMissing ? "exclamationmark.triangle.fill" : "arrow.down.circle.fill")
                    .font(.title3)
                    .foregroundColor(updates.librariesMissing ? Palette.bad : Palette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(notice.title).font(.subheadline.weight(.semibold)).foregroundColor(Palette.ink)
                    Text(notice.detail).font(.footnote).foregroundColor(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        Feedback.tap()
                        updates.open(notice.package)
                    } label: {
                        Text(updates.librariesMissing ? "Install" : "Update")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Capsule().fill(Palette.accent))
                            .foregroundColor(Palette.onAccent)
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
                if !updates.librariesMissing {
                    Button { withAnimation { dismissed = notice.title } } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundColor(Palette.secondary)
                    }
                    .accessibilityLabel("Dismiss")
                }
            }
            .padding(16)
            .glass(radius: 16)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Settings rows: installed and available versions, the check toggle and "Check now".
struct UpdatesSection: View {
    @EnvironmentObject var updates: Updates
    @AppStorage("checkUpdates") private var checkUpdates = true

    var body: some View {
        Section {
            Row(title: "Zircon Libraries", value: updates.installedLibraries ?? "Not installed")
            if let latest = updates.latestLibraries {
                Row(title: "Latest Libraries", value: latest)
            }
            if let latest = updates.latestApp, updates.appUpdate {
                Row(title: "Latest Zircon", value: latest)
            }
            Toggle(isOn: $checkUpdates) {
                Label("Check for updates", systemImage: "arrow.triangle.2.circlepath")
            }
            Button {
                Feedback.tap()
                Task { await updates.check() }
            } label: {
                HStack {
                    Label("Check now", systemImage: "arrow.clockwise")
                    Spacer()
                    if updates.checking { ProgressView() }
                }
            }
            .disabled(updates.checking)
            if let notice = updates.notice {
                Button(notice.title) { updates.open(notice.package) }
            }
        } header: {
            Text("Updates")
        } footer: {
            Text(footer)
        }
    }

    private var footer: String {
        var text = "New app support arrives as Zircon Libraries updates from the Zircon source in Sileo or Zebra."
        if updates.failed {
            text += " The last check failed; check your connection."
        } else if let when = updates.lastChecked {
            text += " Last checked \(when.formatted(date: .abbreviated, time: .shortened))."
        }
        return text
    }
}
