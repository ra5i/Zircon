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
}

struct Finished {
    let output: URL
    let profileID: String
    let status: String
    let components: [Event.Component]
}

@MainActor
final class Session: ObservableObject {
    enum State {
        case empty
        case reading
        case ready(Report)
        case unsupported(Report)
        case patching(phase: String)
        case finished(Finished)
        case stopped(Report)
        case failed(String)
    }

    static let phases = ["Reading app", "Checking components", "Unpacking", "Patching binaries",
                         "Adding components", "Signing", "Writing copy", "Checking copy"]

    @Published private(set) var state: State = .empty
    @Published private(set) var file: URL?
    @Published var conflict: URL?
    private var match: Report?

    let engine = Engine.installed
    private var job: Job?
    private var scoped = false

    var outputFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Zircon")
    }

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
        start(["inspect", file.path, "--json"], onLine: { lines.append($0) }) { [weak self] code in
            guard let self else { return }
            let text = lines.joined(separator: "\n")
            if let report = try? JSONDecoder().decode(Report.self, from: Data(text.utf8)) {
                self.match = report.supported ? report : nil
                self.state = report.supported ? .ready(report) : .unsupported(report)
            } else {
                self.state = .failed(Self.message(fromLines: lines, code: code))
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
        state = .patching(phase: Self.phases[0])
        var finished: Finished?
        var failure: String?
        var args = ["patch", file.path, "-o", output.path, "--json"]
        if replace { args.append("--replace") }
        start(args, onLine: { [weak self] line in
            guard let event = try? JSONDecoder().decode(Event.self, from: Data(line.utf8)) else { return }
            switch event.event {
            case "phase":
                Task { @MainActor in self?.state = .patching(phase: event.phase ?? event.text) }
            case "finished":
                finished = Finished(output: URL(fileURLWithPath: event.output ?? output.path),
                                    profileID: event.profile_id ?? "", status: event.status ?? "",
                                    components: event.components ?? [])
            case "failed":
                failure = event.text
            default: break
            }
        }) { [weak self] code in
            guard let self else { return }
            if code == ExitCode.ok.rawValue, let finished, FileManager.default.fileExists(atPath: finished.output.path) {
                self.state = .finished(finished)
            } else if code == ExitCode.interrupted.rawValue, let match = self.match {
                self.state = .stopped(match)
            } else {
                self.state = .failed(failure ?? "Zircon stopped before the copy was finished (code \(code)).")
            }
        }
    }

    func cancel() { job?.cancel() }

    func reset() {
        guard !isBusy else { return }
        release()
        file = nil
        state = .empty
    }

    private func release() {
        if scoped { file?.stopAccessingSecurityScopedResource() }
        scoped = false
    }

    private func start(_ args: [String], onLine: @escaping (String) -> Void, completion: @escaping (Int32) -> Void) {
        guard engine.isAvailable else {
            state = .failed("Zircon's patching engine isn't installed. Reinstall Zircon from Sileo or Zebra.")
            return
        }
        do {
            try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
            let job = try engine.run(args, workDir: outputFolder, onLine: onLine)
            self.job = job
            DispatchQueue.global(qos: .userInitiated).async {
                let code = job.wait()
                Task { @MainActor in
                    self.job = nil
                    completion(code)
                }
            }
        } catch {
            state = .failed("Zircon couldn't start its patching engine: \(error.localizedDescription)")
        }
    }

    private static func message(fromLines lines: [String], code: Int32) -> String {
        for line in lines.reversed() {
            if let event = try? JSONDecoder().decode(Event.self, from: Data(line.utf8)), event.event == "failed" {
                return event.text
            }
        }
        return "Zircon couldn't check this file (code \(code))."
    }
}
