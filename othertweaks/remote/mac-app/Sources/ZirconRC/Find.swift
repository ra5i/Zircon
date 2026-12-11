import Foundation

final class Finder: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let lock = NSLock()
    private var hosts = Set<String>()
    private var subs = [NetService]()
    private var web: NetServiceBrowser?
    private var gone = false
    private var denied = false
    private var onhit: ((Peer) -> Void)?
    private var ondone: ((Bool) -> Void)?

    private var over: Bool {
        lock.lock()
        defer { lock.unlock() }
        return gone
    }

    func run(hit: @escaping (Peer) -> Void, done: @escaping (Bool) -> Void) {
        onhit = hit
        ondone = done
        DispatchQueue.main.async {
            let b = NetServiceBrowser()
            b.delegate = self
            b.searchForServices(ofType: ZR.svc, inDomain: "local.")
            self.web = b
        }
        DispatchQueue.global().async { self.sweep() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6) { self.end(report: true) }
    }

    func halt() { end(report: false) }

    private func end(report: Bool) {
        lock.lock()
        guard !gone else { lock.unlock(); return }
        gone = true
        let d = denied, f = ondone
        onhit = nil
        ondone = nil
        lock.unlock()
        DispatchQueue.main.async {
            self.web?.stop()
            self.subs.forEach { $0.stop() }
            if report { f?(d) }
        }
    }

    private func add(_ host: String) {
        guard !host.hasPrefix("169.254.") else { return }
        lock.lock()
        let fresh = !gone && hosts.insert(host).inserted
        lock.unlock()
        guard fresh else { return }
        DispatchQueue.global().async {
            guard let n = Finder.probe(host, ms: 1500) else { return }
            self.lock.lock()
            let f = self.gone ? nil : self.onhit
            self.lock.unlock()
            let p = Peer(name: n, host: host)
            DispatchQueue.main.async { f?(p) }
        }
    }

    private func sweep() {
        var all = [String]()
        for (ip, mask) in Net.mine() {
            let m = mask < 0xFFFF_FC00 ? 0xFFFF_FF00 : mask
            let base = ip & m
            let top = base | ~m
            guard top > base + 1 else { continue }
            for h in (base + 1)..<top where h != ip { all.append(Net.text(h)) }
        }
        let gate = DispatchSemaphore(value: 48)
        let grp = DispatchGroup()
        for h in all {
            if over { break }
            gate.wait()
            grp.enter()
            DispatchQueue.global().async {
                defer {
                    gate.signal()
                    grp.leave()
                }
                if let fd = try? Net.open(h, ZR.cport, ms: 600) {
                    close(fd)
                    self.add(h)
                }
            }
        }
        grp.wait()
    }

    static func probe(_ host: String, ms: Int32) -> String? {
        guard let fd = try? Net.open(host, ZR.cport, ms: ms) else { return nil }
        defer { close(fd) }
        Sock.wait(fd, secs: 2)
        let body = Data(String(repeating: "0", count: 32).utf8) + Data(count: 32)
        guard (try? Sock.put(fd, ZR.frame(.hello, body))) != nil,
              let a = try? ZR.read(fd, max: ZR.cmax), a.kind == ZR.Kind.ack.rawValue, a.body.count >= 33 else { return nil }
        let n = String(decoding: a.body.suffix(a.body.count - 33), as: UTF8.self)
        return n.isEmpty ? "iPhone" : n
    }

    func netServiceBrowser(_ b: NetServiceBrowser, didFind s: NetService, moreComing: Bool) {
        subs.append(s)
        s.delegate = self
        s.resolve(withTimeout: 4)
    }

    func netServiceBrowser(_ b: NetServiceBrowser, didNotSearch err: [String: NSNumber]) {
        guard err[NetService.errorCode]?.intValue == -72008 else { return }
        lock.lock()
        denied = true
        lock.unlock()
    }

    func netServiceDidResolveAddress(_ s: NetService) {
        for a in s.addresses ?? [] {
            var sa = sockaddr_in()
            let n = MemoryLayout<sockaddr_in>.size
            guard a.count >= n else { continue }
            _ = withUnsafeMutableBytes(of: &sa) { a.copyBytes(to: $0, count: n) }
            guard sa.sin_family == sa_family_t(AF_INET) else { continue }
            add(Net.text(UInt32(bigEndian: sa.sin_addr.s_addr)))
        }
    }
}
