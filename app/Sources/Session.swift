import Foundation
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
    let summary: String
}

struct Event: Decodable {
    struct Component: Decodable { let name, version: String }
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

    @Published private(set) var state: State = .empty
    @Published private(set) var file: URL?
    @Published private(set) var steps: [Step] = []
    @Published private(set) var console: [String] = []
    @Published var conflict: URL?
    private var match: Report?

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
                self.match = report.supported ? report : nil
                self.state = report.supported ? .ready(report) : .unsupported(report)
            } else {
                self.state = .failed(Self.failure(lines: lines, code: code, log: log, verb: "read this file"))
            }
        }
    }

    /// Starts a patch unless the output exists; then `conflict` asks the user first.
    func requestPatch() {
        guard let file, !isBusy else { return }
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
        steps = Self.phases.map { Step(title: $0, status: .waiting) }
        console = []
        state = .patching
        var finished: Finished?
        var lines: [String] = []
        var args = ["patch", file.path, "-o", output.path, "--json"]
        if replace { args.append("--replace") }
        start(args, name: "patch", onLine: { [weak self] line in
            lines.append(line)
            let event = try? JSONDecoder().decode(Event.self, from: Data(line.utf8))
            if event?.event == "finished", let event {
                finished = Finished(output: URL(fileURLWithPath: event.output ?? output.path),
                                    status: event.status ?? "", components: event.components ?? [])
            }
            Task { @MainActor in
                guard let self else { return }
                self.console.append(Self.readable(line, event: event))
                if event?.event == "phase", let phase = event?.phase { self.enqueue(phase) }
            }
        }) { [weak self] code, log in
            guard let self else { return }
            await self.drained()
            if code == ExitCode.ok.rawValue, let finished, FileManager.default.fileExists(atPath: finished.output.path) {
                self.steps = self.steps.map { Step(title: $0.title, status: .done) }
                try? await Task.sleep(nanoseconds: 450_000_000)   // let the last checkmark draw
                self.state = .finished(finished)
            } else if code == ExitCode.interrupted.rawValue, let match = self.match {
                self.state = .stopped(match)
            } else {
                self.steps = self.steps.map { $0.status == .active ? Step(title: $0.title, status: .failed) : $0 }
                self.state = .failed(Self.failure(lines: lines, code: code, log: log, verb: "patch this app"))
            }
        }
    }

    // Phases can arrive faster than the eye can follow; show each for at least `stepTime`.
    private var queue: [String] = []
    private var draining = false
    private static let stepTime: UInt64 = 280_000_000

    private func enqueue(_ phase: String) {
        queue.append(phase)
        guard !draining else { return }
        draining = true
        Task {
            while !queue.isEmpty {
                advance(to: queue.removeFirst())
                try? await Task.sleep(nanoseconds: Self.stepTime)
            }
            draining = false
        }
    }

    private func drained() async {
        while draining { try? await Task.sleep(nanoseconds: 50_000_000) }
    }

    private func advance(to phase: String) {
        if !steps.contains(where: { $0.title == phase }) { steps.append(Step(title: phase, status: .waiting)) }
        guard let index = steps.firstIndex(where: { $0.title == phase }) else { return }
        for i in steps.indices {
            steps[i].status = i < index ? .done : i == index ? .active : .waiting
        }
    }

    func cancel() { job?.cancel() }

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
            if let event = try? JSONDecoder().decode(Event.self, from: Data(line.utf8)), event.event == "failed" {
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
        let event = try? JSONDecoder().decode(Event.self, from: Data(line.utf8))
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

enum Device {
    static let model: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
    }()
}
