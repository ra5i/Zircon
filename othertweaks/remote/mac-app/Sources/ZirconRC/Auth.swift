import CryptoKit
import Foundation
import Security

struct Ident {
    let id: String
    let key: SymmetricKey
    var raw: Data { key.withUnsafeBytes { Data($0) } }

    private static let svc = "Zircon RC pairing"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept: Ident?

    static func fetch() async -> Ident? {
        await Task.detached { load() }.value
    }

    static func load() -> Ident? {
        lock.lock()
        defer { lock.unlock() }
        if let k = kept { return k }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: svc,
                                kSecReturnAttributes as String: true, kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? [String: Any],
              let id = d[kSecAttrAccount as String] as? String, let k = d[kSecValueData as String] as? Data, k.count == 32 else { return nil }
        kept = Ident(id: id, key: SymmetricKey(data: k))
        return kept
    }

    static func make() throws -> Ident {
        drop()
        var a = [UInt8](repeating: 0, count: 16), b = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &a) == errSecSuccess,
              SecRandomCopyBytes(kSecRandomDefault, 32, &b) == errSecSuccess else { throw CocoaError(.featureUnsupported) }
        let me = Ident(id: a.map { String(format: "%02x", $0) }.joined(), key: SymmetricKey(data: Data(b)))
        let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: svc,
                                  kSecAttrAccount as String: me.id, kSecValueData as String: Data(b),
                                  kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked]
        let s = SecItemAdd(add as CFDictionary, nil)
        guard s == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(s)) }
        return me
    }

    static func drop() {
        lock.lock()
        kept = nil
        lock.unlock()
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: svc] as CFDictionary)
    }
}

enum Pairing {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let sshkey = home.appendingPathComponent(".ssh/zircon_phone")
    static let hosts = home.appendingPathComponent(".ssh/zircon_phone_known_hosts")

    enum Fail: Error, LocalizedError {
        case nokey, nossh, no(String)

        var errorDescription: String? {
            switch self {
            case .nokey: "Set up USB access first: run `zircon-rc setup` once, then try again."
            case .nossh: "No SSH server answered on the iPhone. Install OpenSSH from your package manager."
            case .no(let s): s.isEmpty ? "The iPhone did not accept the pairing." : s
            }
        }
    }

    static func pair(device: USBDevice, ident: Ident) throws {
        guard FileManager.default.fileExists(atPath: sshkey.path) else { throw Fail.nokey }
        var port: UInt16 = 0
        for p: UInt16 in [22, 2222] {
            if let fd = try? USBMux.join(dev: device.id, port: p) {
                Sock.wait(fd, secs: 3)
                let b = (try? Sock.get(fd, 4)) ?? Data()
                close(fd)
                if b == Data("SSH-".utf8) { port = p; break }
            }
        }
        guard port != 0 else { throw Fail.nossh }
        let br = try Bridge(device: device.id, port: port)
        defer { br.close() }
        let ssh = Process()
        ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        ssh.arguments = ["-i", sshkey.path, "-p", String(br.port), "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
                         "-o", "UserKnownHostsFile=\(hosts.path)", "-o", "HostKeyAlias=zircon-rc-phone",
                         "-o", "StrictHostKeyChecking=accept-new", "-o", "ConnectTimeout=8", "root@127.0.0.1",
                         "\"$(jbroot /usr/bin)/zircon-rcctl\" pair \(ident.id)"]
        let inp = Pipe(), err = Pipe()
        ssh.standardInput = inp
        ssh.standardOutput = Pipe()
        ssh.standardError = err
        try ssh.run()
        inp.fileHandleForWriting.write(ident.raw)
        try inp.fileHandleForWriting.close()
        ssh.waitUntilExit()
        guard ssh.terminationStatus == 0 else {
            let m = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw Fail.no(m.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

final class Bridge {
    let port: UInt16
    private let lsn: Int32

    init(device: Int, port target: UInt16) throws {
        let l = socket(AF_INET, SOCK_STREAM, 0)
        var a = sockaddr_in(sin_len: UInt8(MemoryLayout<sockaddr_in>.size), sin_family: sa_family_t(AF_INET), sin_port: 0,
                            sin_addr: in_addr(s_addr: inet_addr("127.0.0.1")), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
        var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &a) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(l, $0, n) == 0 && listen(l, 2) == 0 && getsockname(l, $0, &n) == 0 }
        }
        guard ok else { Darwin.close(l); throw Sock.Gone() }
        lsn = l
        port = UInt16(bigEndian: a.sin_port)
        Thread.detachNewThread {
            while true {
                let c = accept(l, nil, nil)
                if c < 0 { return }
                guard let r = try? USBMux.join(dev: device, port: target) else { Darwin.close(c); continue }
                for (a, b) in [(c, r), (r, c)] {
                    Thread.detachNewThread {
                        var buf = [UInt8](repeating: 0, count: 65536)
                        while true {
                            let n = read(a, &buf, buf.count)
                            if n <= 0 || write(b, buf, n) != n { break }
                        }
                        shutdown(a, SHUT_RDWR)
                        shutdown(b, SHUT_RDWR)
                    }
                }
            }
        }
    }

    func close() {
        shutdown(lsn, SHUT_RDWR)
        Darwin.close(lsn)
    }
}
