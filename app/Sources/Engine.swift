import Foundation

/// Runs the Zircon patcher (`zircon`, Python) as a child process and decodes its JSON output.
/// The same engine ships as /var/jb/usr/bin/zircon; the app never patches on its own.
struct Engine {
    let root: String
    let python: String
    let script: String
    let path: String

    /// The jailbreak root this app was installed into: /var/jb (rootless), "" (rootful),
    /// or the randomised jbroot (roothide). Zircon.app always lives at <root>/Applications.
    static let installed: Engine = {
        let env = ProcessInfo.processInfo.environment
        var roots: [String] = []
        let bundle = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        if let r = bundle.range(of: "/Applications/", options: .backwards) { roots.append(String(bundle[..<r.lowerBound])) }
        roots += ["/var/jb", ""]
        let make = { (root: String) in
            Engine(root: root,
                   python: env["ZIRCON_PYTHON"] ?? root + "/usr/bin/python3",
                   script: env["ZIRCON_ENGINE"] ?? root + "/usr/bin/zircon",
                   path: env["ZIRCON_PATH"] ?? "\(root)/usr/bin:\(root)/bin:/usr/bin:/bin")
        }
        return roots.map(make).first(where: \.isAvailable) ?? make(roots[0])
    }()

    /// rootless, rootful or roothide, judged from where the app is installed.
    /// `root` is resolved through symlinks, and on rootless jailbreaks /var/jb is itself a symlink
    /// (into /private/preboot), so it is compared with /var/jb resolved the same way.
    var flavor: String {
        if root.isEmpty { return "rootful" }
        let varJB = URL(fileURLWithPath: "/var/jb").resolvingSymlinksInPath().path
        return root == "/var/jb" || root == varJB ? "rootless" : "roothide"
    }

    /// The first of these paths that exists, as this app sees the file system. Tools on roothide print
    /// paths relative to the jailbreak root, and reach the real root through /rootfs/...
    func locate(_ paths: [String]) -> String? {
        var candidates: [String] = []
        for path in paths {
            if path.hasPrefix("/rootfs/") { candidates.append(String(path.dropFirst("/rootfs".count))) }
            candidates.append(path)
            if !root.isEmpty, !path.hasPrefix(root), !path.hasPrefix("/rootfs/") { candidates.append(root + path) }
        }
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: python) && FileManager.default.fileExists(atPath: script)
    }

    func run(_ args: [String], workDir: URL, onLine: @escaping (String) -> Void) throws -> Job {
        var environment = ["PATH=\(path)", "TMPDIR=\(workDir.path)/", "HOME=\(NSHomeDirectory())",
                           "LANG=en_US.UTF-8", "PYTHONUNBUFFERED=1"]
        if let home = ProcessInfo.processInfo.environment["ZIRCON_HOME"] { environment.append("ZIRCON_HOME=\(home)") }
        let argv = [python, "-I", script] + args
        do {
            return try Job(argv: argv, environment: environment, onLine: onLine)
        } catch let error as SpawnError where error.code == EACCES || error.code == EPERM {
            // Some setups refuse a direct spawn of python but allow the jailbreak's shell to start it.
            let shell = root + "/bin/sh"
            guard FileManager.default.isExecutableFile(atPath: shell) else { throw error }
            return try Job(argv: [shell, "-c", "exec \"$0\" \"$@\""] + argv, environment: environment, onLine: onLine)
        }
    }
}

struct SpawnError: LocalizedError {
    let path: String
    let code: Int32
    var errorDescription: String? { "\(path): \(String(cString: strerror(code))) (error \(code))" }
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
            throw SpawnError(path: argv[0], code: rc)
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
