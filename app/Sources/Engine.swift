import Foundation

/// Runs the Zircon patcher (`zircon`, Python) as a child process and decodes its JSON output.
/// The same engine ships as /var/jb/usr/bin/zircon; the app never patches on its own.
struct Engine {
    let python: String
    let script: String
    let path: String

    static let installed = Engine(
        python: env("ZIRCON_PYTHON") ?? "/var/jb/usr/bin/python3",
        script: env("ZIRCON_ENGINE") ?? "/var/jb/usr/bin/zircon",
        path: env("ZIRCON_PATH") ?? "/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin")

    var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: python) && FileManager.default.fileExists(atPath: script)
    }

    private static func env(_ key: String) -> String? { ProcessInfo.processInfo.environment[key] }

    func run(_ args: [String], workDir: URL, onLine: @escaping (String) -> Void) throws -> Job {
        var environment = ["PATH=\(path)", "TMPDIR=\(workDir.path)/", "HOME=\(NSHomeDirectory())",
                           "LANG=en_US.UTF-8", "PYTHONUNBUFFERED=1"]
        if let home = Engine.env("ZIRCON_HOME") { environment.append("ZIRCON_HOME=\(home)") }
        return try Job(argv: [python, "-I", script] + args, environment: environment, onLine: onLine)
    }
}

/// One child process. iOS has no Process/NSTask, so this is posix_spawn with a pipe.
final class Job: @unchecked Sendable {
    private(set) var pid: pid_t = 0
    private let done = DispatchSemaphore(value: 0)
    private(set) var status: Int32 = -1

    init(argv: [String], environment: [String], onLine: @escaping (String) -> Void) throws {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { throw POSIXError(.EMFILE) }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, fds[0])

        let cArgs = argv.map { strdup($0) } + [nil]
        let cEnv = environment.map { strdup($0) } + [nil]
        defer { (cArgs + cEnv).forEach { free($0) } }
        let rc = posix_spawn(&pid, argv[0], &actions, nil, cArgs, cEnv)
        close(fds[1])
        guard rc == 0 else {
            close(fds[0])
            throw POSIXError(POSIXErrorCode(rawValue: rc) ?? .ENOENT)
        }

        let reader = FileHandle(fileDescriptor: fds[0], closeOnDealloc: true)
        let pid = self.pid
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buffer = Data()
            while true {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of: 0x0A) {
                    let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex...nl)
                    onLine(line)
                }
            }
            if !buffer.isEmpty { onLine(String(decoding: buffer, as: UTF8.self)) }
            var raw: Int32 = 0
            waitpid(pid, &raw, 0)
            self?.status = (raw & 0x7F) == 0 ? (raw >> 8) & 0xFF : 128 + (raw & 0x7F)
            self?.done.signal()
        }
    }

    func cancel() { if pid > 0 { kill(pid, SIGTERM) } }

    @discardableResult
    func wait() -> Int32 { done.wait(); done.signal(); return status }
}

enum ExitCode: Int32 {
    case ok = 0, usage = 2, unreadable = 3, unsupported = 4, noSpace = 5, interrupted = 6, tooling = 7
}
