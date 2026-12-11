import Darwin
import Foundation

struct USBDevice: Equatable, Identifiable {
    let id: Int
    let pid: Int
    let serial: String
}

struct Peer: Identifiable, Hashable {
    let name: String
    let host: String
    var id: String { host }
}

enum Via {
    case usb(USBDevice)
    case net(Peer)

    func open(_ port: UInt16) throws -> Int32 {
        switch self {
        case .usb(let d): return try USBMux.join(dev: d.id, port: port)
        case .net(let p): return try Net.open(p.host, port)
        }
    }
}

enum LinkError: Error, LocalizedError {
    case nomux, refused(Int), bad, away, nonet, timeout

    var errorDescription: String? {
        switch self {
        case .nomux: "usbmuxd is not running"
        case .refused(3): "The iPhone refused the connection. Is Zircon RC installed and running on it?"
        case .refused(2): "The iPhone was disconnected"
        case .refused(let n): "usbmuxd error \(n)"
        case .bad: "Unexpected reply from usbmuxd"
        case .away: "The iPhone is not hosting. Tap Host in Zircon RC on the iPhone."
        case .nonet: "Can't reach the iPhone. Check that both are on the same Wi-Fi and that Zircon RC may use the local network."
        case .timeout: "The iPhone did not answer"
        }
    }
}

enum USBMux {
    static let path = "/var/run/usbmuxd"

    static func open() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LinkError.nomux }
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &a.sun_path) { b in
            _ = path.withCString { strncpy(b.baseAddress!.assumingMemoryBound(to: CChar.self), $0, b.count - 1) }
        }
        let ok = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { close(fd); throw LinkError.nomux }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    private static func ask(_ fd: Int32, _ body: [String: Any]) throws -> [String: Any] {
        var m = body
        m["ClientVersionString"] = "zircon-rc"
        m["ProgName"] = "Zircon RC"
        let pl = try PropertyListSerialization.data(fromPropertyList: m, format: .xml, options: 0)
        var h = Data()
        for v in [UInt32(16 + pl.count), 1, 8, 1] { withUnsafeBytes(of: v.littleEndian) { h.append(contentsOf: $0) } }
        try Sock.put(fd, h + pl)
        let r = try Sock.get(fd, 16)
        let n = Int(r.withUnsafeBytes { $0.load(as: UInt32.self).littleEndian })
        guard n >= 16, n < 1 << 20 else { throw LinkError.bad }
        let b = try Sock.get(fd, n - 16)
        guard let d = try PropertyListSerialization.propertyList(from: b, format: nil) as? [String: Any] else { throw LinkError.bad }
        return d
    }

    static func devs() throws -> [USBDevice] {
        let fd = try open()
        defer { close(fd) }
        let r = try ask(fd, ["MessageType": "ListDevices"])
        let all = r["DeviceList"] as? [[String: Any]] ?? []
        return all.compactMap { e in
            guard let p = e["Properties"] as? [String: Any], (p["ConnectionType"] as? String) == "USB",
                  let id = e["DeviceID"] as? Int else { return nil }
            return USBDevice(id: id, pid: p["ProductID"] as? Int ?? 0, serial: p["SerialNumber"] as? String ?? "")
        }
    }

    static func join(dev: Int, port: UInt16) throws -> Int32 {
        let fd = try open()
        do {
            let r = try ask(fd, ["MessageType": "Connect", "DeviceID": dev, "PortNumber": Int(port.bigEndian)])
            let n = r["Number"] as? Int ?? -1
            guard n == 0 else { throw LinkError.refused(n) }
            return fd
        } catch {
            close(fd)
            throw error
        }
    }
}

enum Net {
    static func open(_ host: String, _ port: UInt16, ms: Int32 = 3000) throws -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LinkError.nonet }
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &a.sin_addr) == 1 else { close(fd); throw LinkError.nonet }
        let fl = fcntl(fd, F_GETFL)
        _ = fcntl(fd, F_SETFL, fl | O_NONBLOCK)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let r = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if r != 0 {
            guard errno == EINPROGRESS else { let e = errno; close(fd); throw map(e) }
            var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            let n = poll(&p, 1, ms)
            if n == 0 { close(fd); throw LinkError.timeout }
            var err: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
            if n < 0 || err != 0 { close(fd); throw map(err != 0 ? err : errno) }
        }
        _ = fcntl(fd, F_SETFL, fl)
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    private static func map(_ e: Int32) -> LinkError {
        switch e {
        case ECONNREFUSED: .away
        case ETIMEDOUT: .timeout
        default: .nonet
        }
    }

    static func mine() -> [(ip: UInt32, mask: UInt32)] {
        var all: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&all) == 0 else { return [] }
        defer { freeifaddrs(all) }
        var out: [(UInt32, UInt32)] = []
        var p = all
        while let c = p?.pointee {
            p = c.ifa_next
            let n = String(cString: c.ifa_name)
            guard (n.hasPrefix("en") || n.hasPrefix("bridge")), Int32(c.ifa_flags) & IFF_UP != 0,
                  let a = c.ifa_addr, a.pointee.sa_family == sa_family_t(AF_INET), let m = c.ifa_netmask else { continue }
            let ip = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = m.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            if ip >> 16 == 0xA9FE { continue }
            out.append((ip, mask))
        }
        return out
    }

    static func text(_ ip: UInt32) -> String {
        "\(ip >> 24).\(ip >> 16 & 255).\(ip >> 8 & 255).\(ip & 255)"
    }
}

enum Sock {
    struct Gone: Error {}

    static func put(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { raw in
            var o = 0
            while o < raw.count {
                let n = write(fd, raw.baseAddress! + o, raw.count - o)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw Gone() }
                o += n
            }
        }
    }

    static func get(_ fd: Int32, _ count: Int) throws -> Data {
        var d = Data(count: count)
        var o = 0
        try d.withUnsafeMutableBytes { raw in
            while o < count {
                let n = read(fd, raw.baseAddress! + o, count - o)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw Gone() }
                o += n
            }
        }
        return d
    }

    static func limit(_ fd: Int32, secs: Int) {
        var tv = timeval(tv_sec: secs, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }

    static func wait(_ fd: Int32, secs: Int) {
        var tv = timeval(tv_sec: secs, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }
}
