import Foundation
import UIKit
import UIKit

struct Report: Decodable {
    struct Result: Decodable { let env, outcome, detail, device, ios, date, source: String }
    struct Issue: Decodable { let text: String; let link: String? }
    struct Record: Decodable { let target_ios: String?; let results: [Result]?; let issues: [Issue]? }

    let name: String?
    let bundle_id: String?
    let version: String?
    let build: String?
    let minimum_ios: String?
    let supported: Bool
    let mode: String?
    let reason: String?
    let profile_id: String?
    let status: String?
    let record: Record?
    let components: [String]?
    let available: [Framework]?
    let can_choose: Bool?
    let summary: String

    /// A framework Zircon can add, and how many of this app's imports it would replace.
    struct Framework: Decodable, Identifiable {
        let name: String
        let about: String?
        let matches: Int?
        var id: String { name }
        var shortName: String {
            let short = name.replacingOccurrences(of: "Zircon", with: "").replacingOccurrences(of: "Compat", with: "")
            return short == "iOS164" ? "iOS 16.4" : short
        }
    }
}

/// One JSON line from `zircon --json`. Decoding is lenient on purpose: a missing or null field in one
/// event must never turn a finished patch into a reported failure.
struct Event: Decodable {
    struct Component: Decodable {
        let name: String
        let version: String?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "?"
            version = try? c.decodeIfPresent(String.self, forKey: .version)
        }
        init(name: String, version: String?) { self.name = name; self.version = version }
        enum CodingKeys: String, CodingKey { case name, version }
    }
    let event: String
    let text: String
    let phase: String?
    let code: Int32?
    let output: String?
    let profile_id: String?
    let status: String?
    let components: [Component]?
    let traceback: String?
    let t: String?
    let progress: Double?

    enum CodingKeys: String, CodingKey {
        case event, text, phase, code, output, profile_id, status, components, traceback, t, progress
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        event = try c.decode(String.self, forKey: .event)
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        phase = try? c.decodeIfPresent(String.self, forKey: .phase)
        code = try? c.decodeIfPresent(Int32.self, forKey: .code)
        output = try? c.decodeIfPresent(String.self, forKey: .output)
        profile_id = try? c.decodeIfPresent(String.self, forKey: .profile_id)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        components = try? c.decodeIfPresent([Component].self, forKey: .components)
        traceback = try? c.decodeIfPresent(String.self, forKey: .traceback)
        t = try? c.decodeIfPresent(String.self, forKey: .t)
        progress = try? c.decodeIfPresent(Double.self, forKey: .progress)
    }

    static func decode(_ line: String) -> Event? {
        try? JSONDecoder().decode(Event.self, from: Data(line.utf8))
    }
}

struct Finished {
    let output: URL
    let status: String
    let components: [Event.Component]
}

struct Failure {
    let message: String
    let detail: String?   // traceback or the last lines of output
    let log: URL?
}

/// One line of the step list shown while patching.
struct Step: Identifiable, Equatable {
    enum Status: Equatable { case waiting, active, done, failed }
    let title: String
    var status: Status
    var progress: Double? = nil   // 0...1 while active, when the patcher reports it
    var id: String { title }
}

@MainActor
final class Session: ObservableObject {
    enum State {
        case empty
        case reading
        case ready(Report)
        case unsupported(Report)
        case patching
        case finished(Finished)
        case stopped(Report)
        case failed(Failure)

        /// Identity for transitions between screens.
        var key: String {
            switch self {
            case .empty: return "empty"
            case .reading: return "reading"
            case .ready: return "ready"
            case .unsupported: return "unsupported"
            case .patching, .finished: return "run"
            case .stopped: return "stopped"
            case .failed: return "failed"
            }
        }
    }

    /// The phases `zircon patch --json` reports, in order.
    static let phases = ["Reading app", "Checking components", "Unpacking", "Patching binaries",
                         "Signing", "Writing copy", "Checking copy"]

    @Published private(set) var state: State = .empty {
        didSet {
            switch state {
            case .finished:
                // Lands with the check mark drawing in SuccessBadge, not before it.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { Feedback.success() }
            case .failed: Feedback.failure()
            default: break
            }
        }
    }
    @Published private(set) var file: URL?
    @Published private(set) var steps: [Step] = []
    @Published private(set) var console: [String] = []
    @Published var conflict: URL?
    /// Stop was requested and the engine hasn't exited yet.
    @Published private(set) var stopping = false
    /// The frameworks the next patch adds. Starts as Zircon's choice, or the user's last choice for this app.
    @Published private(set) var chosen: [String] = []
    @Published var bundleID = ""
    @Published var icon: UIImage?
    @Published var refused = false

    var newID: String { bundleID.trimmingCharacters(in: .whitespacesAndNewlines) }
    var bundleIDValid: Bool {
        newID.isEmpty || (newID.count <= 155 &&
            newID.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil)
    }

    func open(_ url: URL) {
        guard url.isFileURL else { return }
        if isBusy { refused = true } else { choose(url) }
    }
    private var match: Report?

    /// Zircon's own choice for the app on screen: the profile's or the automatic one.
    var detected: [String] { match?.components ?? [] }
    var isCustom: Bool { Set(chosen) != Set(detected) }
    var checksCopy: Bool { UserDefaults.standard.bool(forKey: "checkCopy") }

    func toggle(_ name: String) {
        guard let available = match?.available else { return }
        var set = Set(chosen)
        if set.contains(name) { set.remove(name) } else { set.insert(name) }
        chosen = available.map(\.name).filter(set.contains)
        remember()
    }

    func resetFrameworks() {
        chosen = detected
        remember()
    }

    private func remember() {
        guard let id = match?.bundle_id else { return }
        UserDefaults.standard.set(isCustom ? chosen : nil, forKey: "frameworks." + id)
    }

    private func recalled(for report: Report) -> [String] {
        // A profile build keeps the profile's frameworks; a choice saved for another build doesn't replace its edits.
        if report.mode == "profile" { return report.components ?? [] }
        let names = (report.available ?? []).map(\.name)
        if let id = report.bundle_id, let saved = UserDefaults.standard.stringArray(forKey: "frameworks." + id) {
            let kept = names.filter(saved.contains)
            if !kept.isEmpty { return kept }
        }
        return report.components ?? []
    }

    let engine = Engine.installed
    private var job: Job?
    private var scoped = false

    var outputFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Zircon")
    }
    var logFolder: URL { outputFolder.appendingPathComponent("Logs") }

    var isBusy: Bool {
        switch state {
        case .reading, .patching: return true
        default: return false
        }
    }

    func defaultOutput(for ipa: URL) -> URL {
        outputFolder.appendingPathComponent(ipa.deletingPathExtension().lastPathComponent + "_ZIRCON.ipa")
    }

    func choose(_ url: URL) {
        guard !isBusy else { return }
        release()
        match = nil
        bundleID = ""
        icon = nil
        scoped = url.startAccessingSecurityScopedResource()
        file = url
        inspect()
    }

    func inspect() {
        guard let file else { return }
        state = .reading
        var lines: [String] = []
        start(["inspect", file.path, "--json"], name: "inspect", onLine: { lines.append($0) }) { [weak self] code, log in
            guard let self else { return }
            let text = lines.joined(separator: "\n")
            if let report = try? JSONDecoder().decode(Report.self, from: Data(text.utf8)) {
                // Nothing detected, but some framework matches: let the user choose instead of refusing.
                let usable = report.supported || report.can_choose == true
                self.match = usable ? report : nil
                self.chosen = usable ? self.recalled(for: report) : []
                self.state = usable ? .ready(report) : .unsupported(report)
            } else {
                self.state = .failed(Self.failure(lines: lines, code: code, log: log, verb: "read this file"))
            }
        }
    }

    /// Runs the failed step again: the patch if the app was read, otherwise the read.
    func retry() {
        guard !isBusy else { return }
        if match != nil, !chosen.isEmpty { requestPatch() } else { inspect() }
    }

    /// Starts a patch unless the output exists; then `conflict` asks the user first.
    func requestPatch() {
        guard let file, !isBusy, !chosen.isEmpty else { return }
        let output = defaultOutput(for: file)
        if FileManager.default.fileExists(atPath: output.path) {
            conflict = output
        } else {
            patch(to: output, replace: false)
        }
    }

    func freeName(near url: URL) -> URL {
        let stem = url.deletingPathExtension().lastPathComponent
        var n = 2
        var candidate = url
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = url.deletingLastPathComponent().appendingPathComponent("\(stem) \(n).ipa")
            n += 1
        }
        return candidate
    }

    func patch(to output: URL, replace: Bool) {
        guard let file, !isBusy else { return }
        conflict = nil
        let check = checksCopy
        reported = [:]
        startTicker()
        steps = Self.phases.filter { check || $0 != "Checking copy" }.map { Step(title: $0, status: .waiting) }
        console = []
        stopping = false
        state = .patching
        let awake = KeepAwake()
        var finished: Finished?
        var lines: [String] = []
        var args = ["patch", file.path, "-o", output.path, "--json"]
        if replace { args.append("--replace") }
        if isCustom { args += ["--frameworks", chosen.joined(separator: ",")] }
        if !check { args.append("--no-check") }
        if !newID.isEmpty { args += ["--bundle-id", newID] }
        var iconDir: URL?
        if let icon {
            let dir = outputFolder.appendingPathComponent(".icon-" + UUID().uuidString)
            do {
                try IconSet.write(icon, to: dir)
                args += ["--icon", dir.path]
                iconDir = dir
            } catch {
                console.append("The new icon could not be saved: \(error.localizedDescription)")
            }
        }
        start(args, name: "patch", onLine: { [weak self] line in
            lines.append(line)
            let event = Event.decode(line)
            if event?.event == "finished", let event {
                finished = Finished(output: URL(fileURLWithPath: event.output ?? output.path),
                                    status: event.status ?? "", components: event.components ?? [])
            }
            Task { @MainActor in
                guard let self else { return }
                if event?.event == "progress" {
                    if let phase = event?.phase, let value = event?.progress { self.report(value, for: phase) }
                    return
                }
                self.console.append(Self.readable(line, event: event))
                if event?.event == "phase", let phase = event?.phase { self.enqueue(phase) }
            }
        }) { [weak self] code, log in
            defer {
                awake.end()
                if let iconDir { try? FileManager.default.removeItem(at: iconDir) }
            }
            guard let self else { return }
            defer { self.stopping = false; self.ticker?.cancel() }
            await self.drained()
            // Exit 0 with the copy on disk is a finished patch, even if the last event was lost or unreadable.
            // The path may be printed relative to the jailbreak root, so look it up in each form.
            var result = finished ?? self.fallbackFinished(output: output)
            if let found = result, let path = self.engine.locate([found.output.path, output.path]) {
                result = Finished(output: URL(fileURLWithPath: path), status: found.status, components: found.components)
            }
            if code == ExitCode.ok.rawValue, let result, FileManager.default.fileExists(atPath: result.output.path) {
                await self.finishActive()
                self.steps = self.steps.map { Step(title: $0.title, status: .done) }
                try? await Task.sleep(nanoseconds: 450_000_000)   // let the last checkmark draw
                self.state = .finished(result)
            } else if code == ExitCode.interrupted.rawValue, let match = self.match {
                self.state = .stopped(match)
            } else {
                self.steps = self.steps.map { $0.status == .active ? Step(title: $0.title, status: .failed) : $0 }
                self.state = .failed(Self.failure(lines: lines, code: code, log: log, verb: "patch this app"))
            }
        }
    }

    private func fallbackFinished(output: URL) -> Finished? {
        guard FileManager.default.fileExists(atPath: output.path) else { return nil }
        return Finished(output: output, status: match?.status ?? "",
                        components: chosen.map { Event.Component(name: $0, version: nil) })
    }

    private func report(_ value: Double, for phase: String) {
        // The ring catches up in tick(); a phase can report before the queue makes it active.
        reported[phase] = min(max(value, 0), 1)
    }

    // Phases can arrive faster than the eye can follow; show each for at least `stepTime`.
    private var queue: [String] = []
    private var reported: [String: Double] = [:]
    private var draining = false
    private static let stepTime: UInt64 = 280_000_000

    private func enqueue(_ phase: String) {
        queue.append(phase)
        guard !draining else { return }
        draining = true
        Task {
            while !queue.isEmpty {
                await finishActive()
                advance(to: queue.removeFirst())
                try? await Task.sleep(nanoseconds: Self.stepTime)
            }
            draining = false
        }
    }

    /// Lets the active ring count up to 100 before its stage turns into a check mark, so a fast stage
    /// still shows its count instead of jumping from 0 to done.
    private func finishActive() async {
        guard let i = steps.firstIndex(where: { $0.status == .active }) else { return }
        reported[steps[i].title] = 1
        while steps.indices.contains(i), steps[i].status == .active, (steps[i].progress ?? 0) < 1 {
            try? await Task.sleep(nanoseconds: Self.frame)
        }
    }

    /// The shown percentage follows the reported one at no more than 100% per `countTime` seconds, so
    /// it counts through every number instead of jumping.
    private static let countTime = 0.9
    private static let frame: UInt64 = 30_000_000
    private var ticker: Task<Void, Never>?

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            let stepSize = Double(Self.frame) / 1e9 / Self.countTime
            while !Task.isCancelled {
                guard let self else { return }
                if let i = self.steps.firstIndex(where: { $0.status == .active }) {
                    let shown = self.steps[i].progress ?? 0
                    let target = self.reported[self.steps[i].title] ?? 0
                    if shown < target { self.steps[i].progress = min(target, shown + stepSize) }
                }
                try? await Task.sleep(nanoseconds: Self.frame)
            }
        }
    }

    private func drained() async {
        while draining { try? await Task.sleep(nanoseconds: 50_000_000) }
    }

    private func advance(to phase: String) {
        if !steps.contains(where: { $0.title == phase }) { steps.append(Step(title: phase, status: .waiting)) }
        guard let index = steps.firstIndex(where: { $0.title == phase }) else { return }
        if steps[..<index].contains(where: { $0.status != .done }) { Feedback.step() }
        for i in steps.indices {
            steps[i].status = i < index ? .done : i == index ? .active : .waiting
            steps[i].progress = i == index ? 0 : nil
        }
    }

    func cancel() {
        guard case .patching = state, !stopping, let job else { return }
        stopping = true
        job.cancel()
    }

    func reset() {
        guard !isBusy else { return }
        release()
        file = nil
        steps = []
        state = .empty
    }

    private func release() {
        if scoped { file?.stopAccessingSecurityScopedResource() }
        scoped = false
    }

    private func start(_ args: [String], name: String, onLine: @escaping (String) -> Void,
                       completion: @escaping @MainActor (Int32, URL?) async -> Void) {
        let log = RunLog(engine: engine, args: args, name: name, file: file)
        guard engine.isAvailable else {
            log.add("Engine missing: python \(engine.python), script \(engine.script)")
            let url = log.save(to: logFolder, code: nil)
            state = .failed(Failure(message: "The patcher is missing at \(engine.script). Reinstall Zircon.",
                                    detail: nil, log: url))
            return
        }
        do {
            try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
            let job = try engine.run(args, workDir: outputFolder) { line in
                log.add(line)
                onLine(line)
            }
            self.job = job
            let folder = logFolder
            DispatchQueue.global(qos: .userInitiated).async {
                let code = job.wait()
                let url = log.save(to: folder, code: code)
                Task { @MainActor in
                    self.job = nil
                    await completion(code, url)
                }
            }
        } catch {
            log.add("Spawn failed: \(error.localizedDescription)")
            let url = log.save(to: logFolder, code: nil)
            state = .failed(Failure(message: "Couldn't start the patcher. \(error.localizedDescription)",
                                    detail: nil, log: url))
        }
    }

    // MARK: - Messages

    private static func failure(lines: [String], code: Int32, log: URL?, verb: String) -> Failure {
        for line in lines.reversed() {
            if let event = Event.decode(line), event.event == "failed" {
                return Failure(message: event.text, detail: event.traceback, log: log)
            }
        }
        let tail = lines.suffix(12).joined(separator: "\n")
        return Failure(message: "Zircon couldn't \(verb). " + describe(code: code),
                       detail: tail.isEmpty ? nil : tail, log: log)
    }

    nonisolated static func describe(code: Int32) -> String {
        if code > 128 {
            let signal = code - 128
            let name = String(cString: strsignal(signal))
            if signal == SIGKILL {
                return "iOS ended the patcher (\(name)), usually because it ran low on memory. Close other apps and try again."
            }
            return "The patcher was ended by signal \(signal) (\(name))."
        }
        if code == 0 { return "The patcher finished, but the copy wasn't found where it was written. Check Settings → Debug logs." }
        return "The patcher stopped with code \(code)."
    }

    /// One output line as people read it in the debug console.
    nonisolated static func readable(_ line: String, event: Event?) -> String {
        guard let event else { return line }
        switch event.event {
        case "debug": return "\(event.t?.trimmingCharacters(in: .whitespaces) ?? "") \(event.text)"
        case "phase": return "▸ \(event.text)"
        case "finished": return "✓ \(event.text)"
        case "failed": return "✗ \(event.text)" + (event.traceback.map { "\n" + $0 } ?? "")
        default: return event.text
        }
    }
}

/// Collects everything one patcher run prints and saves it under Documents/Zircon/Logs.
final class RunLog: @unchecked Sendable {
    private var lines: [String] = []
    private let lock = NSLock()
    private let started = Date()
    private let name: String
    private let header: [String]

    @MainActor init(engine: Engine, args: [String], name: String, file: URL?) {
        self.name = name + (file.map { " " + $0.deletingPathExtension().lastPathComponent } ?? "")
        let info = Bundle.main.infoDictionary
        header = [
            "Zircon \(info?["CFBundleShortVersionString"] as? String ?? "?")",
            "Device: \(Device.model), iOS \(UIDevice.current.systemVersion)",
            "Jailbreak: \(engine.flavor) (root \"\(engine.root)\")",
            "Python: \(engine.python)",
            "Engine: \(engine.script)",
            "Command: zircon \(args.joined(separator: " "))",
            "Started: \(ISO8601DateFormatter().string(from: Date()))",
            String(repeating: "-", count: 40),
        ]
    }

    func add(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        let event = Event.decode(line)
        if event?.event == "progress" { return }
        lines.append(Session.readable(line, event: event))
    }

    @discardableResult
    func save(to folder: URL, code: Int32?) -> URL? {
        lock.lock(); defer { lock.unlock() }
        let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
        let footer = [String(repeating: "-", count: 40),
                      code.map { "Exit code \($0) after \(seconds) s. " + ($0 == 0 ? "OK." : Session.describe(code: $0)) }
                          ?? "Not started."]
        let text = (header + lines + footer).joined(separator: "\n") + "\n"
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        stamp.locale = Locale(identifier: "en_US_POSIX")
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = folder.appendingPathComponent("\(stamp.string(from: started)) \(safe).log")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}

/// Keeps the screen on and asks iOS for background time while a patch runs, so a long patch isn't
/// suspended halfway when the phone locks.
@MainActor
final class KeepAwake {
    private var task: UIBackgroundTaskIdentifier = .invalid
    init() {
        UIApplication.shared.isIdleTimerDisabled = true
        task = UIApplication.shared.beginBackgroundTask(withName: "Patch") { [weak self] in self?.end() }
    }
    func end() {
        UIApplication.shared.isIdleTimerDisabled = false
        if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
    }
}

enum Device {
    static let model: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
    }()
}
