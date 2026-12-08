import CryptoKit
import Foundation
import Security

/// This Mac's Zircon RC identity: a random client ID and a 32-byte pairing key in the login Keychain.
struct Identity {
    let clientID: String
    let key: SymmetricKey
    var keyData: Data { key.withUnsafeBytes { Data($0) } }

    private static let service = "Zircon RC pairing"

    static func load() -> Identity? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnAttributes as String: true, kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? [String: Any],
              let id = d[kSecAttrAccount as String] as? String, let k = d[kSecValueData as String] as? Data, k.count == 32 else { return nil }
        return Identity(clientID: id, key: SymmetricKey(data: k))
    }

    static func create() throws -> Identity {
        remove()
        var id = [UInt8](repeating: 0, count: 16), k = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &id) == errSecSuccess,
              SecRandomCopyBytes(kSecRandomDefault, 32, &k) == errSecSuccess else { throw CocoaError(.featureUnsupported) }
        let ident = Identity(clientID: id.map { String(format: "%02x", $0) }.joined(), key: SymmetricKey(data: Data(k)))
        let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: ident.clientID, kSecValueData as String: Data(k),
                                  kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked]
        let st = SecItemAdd(add as CFDictionary, nil)
        guard st == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(st)) }
        return ident
    }

    static func remove() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }
}

/// Installs this Mac's pairing key on the phone, over USB SSH with the Zircon RC Helper key.
/// The owner set that key up once with `zircon-rc setup`; it already proves they control the phone.
enum Pairing {
    static let sshKey = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/zircon_phone")
    static let knownHosts = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/zircon_phone_known_hosts")

    enum Failure: Error, LocalizedError {
        case noHelperKey, noSSH, rejected(String)
        var errorDescription: String? {
            switch self {
            case .noHelperKey: "Set up USB access first: run `zircon-rc setup` once, then try again."
            case .noSSH: "No SSH server answered on the iPhone. Install OpenSSH from your package manager."
            case .rejected(let s): s.isEmpty ? "The iPhone did not accept the pairing." : s
            }
        }
    }

    static func pair(device: USBDevice, identity: Identity) throws {
        guard FileManager.default.fileExists(atPath: sshKey.path) else { throw Failure.noHelperKey }
        var port: UInt16 = 0
        for p: UInt16 in [22, 2222] {
            if let fd = try? USBMux.connect(device: device.id, port: p) {
                var tv = timeval(tv_sec: 3, tv_usec: 0)
                setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                let banner = (try? Socket.readExact(fd, 4)) ?? Data()
                close(fd)
                if banner == Data("SSH-".utf8) { port = p; break }
            }
        }
        guard port != 0 else { throw Failure.noSSH }
        let bridge = try Bridge(device: device.id, port: port)
        defer { bridge.close() }
        let ssh = Process()
        ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        ssh.arguments = ["-i", sshKey.path, "-p", String(bridge.localPort), "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
                         "-o", "UserKnownHostsFile=\(knownHosts.path)", "-o", "HostKeyAlias=zircon-rc-phone",
                         "-o", "StrictHostKeyChecking=accept-new", "-o", "ConnectTimeout=8", "root@127.0.0.1",
                         "\"$(jbroot /usr/local/bin)/zircon-rcctl\" pair \(identity.clientID)"]
        let input = Pipe(), errPipe = Pipe()
        ssh.standardInput = input
        ssh.standardOutput = Pipe()
        ssh.standardError = errPipe
        try ssh.run()
        input.fileHandleForWriting.write(identity.keyData)
        try input.fileHandleForWriting.close()
        ssh.waitUntilExit()
        guard ssh.terminationStatus == 0 else {
            let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw Failure.rejected(msg.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

/// 127.0.0.1:<random> on this Mac, forwarded through usbmuxd to one port on the phone.
final class Bridge {
    let localPort: UInt16
    private let listener: Int32
    private let device: Int, port: UInt16

    init(device: Int, port: UInt16) throws {
        self.device = device; self.port = port
        let l = socket(AF_INET, SOCK_STREAM, 0)
        var a = sockaddr_in(sin_len: UInt8(MemoryLayout<sockaddr_in>.size), sin_family: sa_family_t(AF_INET), sin_port: 0,
                            sin_addr: in_addr(s_addr: inet_addr("127.0.0.1")), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &a) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(l, $0, len) == 0 && listen(l, 2) == 0 && getsockname(l, $0, &len) == 0 }
        }
        guard ok else { Darwin.close(l); throw Socket.Closed() }
        listener = l
        localPort = UInt16(bigEndian: a.sin_port)
        Thread.detachNewThread { [device, port] in
            while true {
                let c = accept(l, nil, nil)
                if c < 0 { return }
                guard let r = try? USBMux.connect(device: device, port: port) else { Darwin.close(c); continue }
                for (src, dst) in [(c, r), (r, c)] {
                    Thread.detachNewThread {
                        var buf = [UInt8](repeating: 0, count: 65536)
                        while true {
                            let n = read(src, &buf, buf.count)
                            if n <= 0 || write(dst, buf, n) != n { break }
                        }
                        shutdown(src, SHUT_RDWR); shutdown(dst, SHUT_RDWR)
                    }
                }
            }
        }
    }

    func close() { shutdown(listener, SHUT_RDWR); Darwin.close(listener) }
}
