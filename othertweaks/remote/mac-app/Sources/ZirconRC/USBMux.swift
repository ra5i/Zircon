import Foundation

/// Client for the system usbmuxd at /var/run/usbmuxd (plist protocol, version 1).
struct USBDevice: Equatable, Identifiable {
    let id: Int
    let productID: Int
    let serial: String   // used only to bind a session to one phone; never shown or logged
}

enum USBMuxError: Error, LocalizedError {
    case unavailable, refused(Int), malformed
    var errorDescription: String? {
        switch self {
        case .unavailable: "usbmuxd is not running"
        case .refused(3): "The iPhone refused the connection. Is Zircon RC installed and running on it?"
        case .refused(2): "The iPhone was disconnected"
        case .refused(let n): "usbmuxd error \(n)"
        case .malformed: "Unexpected reply from usbmuxd"
        }
    }
}

enum USBMux {
    static let path = "/var/run/usbmuxd"

    static func open() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw USBMuxError.unavailable }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            _ = path.withCString { strncpy(buf.baseAddress!.assumingMemoryBound(to: CChar.self), $0, buf.count - 1) }
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { close(fd); throw USBMuxError.unavailable }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    private static func request(_ fd: Int32, _ body: [String: Any], tag: UInt32 = 1) throws -> [String: Any] {
        var msg = body
        msg["ClientVersionString"] = "zircon-rc"
        msg["ProgName"] = "Zircon RC"
        let plist = try PropertyListSerialization.data(fromPropertyList: msg, format: .xml, options: 0)
        var header = Data()
        for v in [UInt32(16 + plist.count), 1, 8, tag] { withUnsafeBytes(of: v.littleEndian) { header.append(contentsOf: $0) } }
        try Socket.writeAll(fd, header + plist)
        let h = try Socket.readExact(fd, 16)
        let total = Int(h.withUnsafeBytes { $0.load(as: UInt32.self).littleEndian })
        guard total >= 16, total < 1 << 20 else { throw USBMuxError.malformed }
        let reply = try Socket.readExact(fd, total - 16)
        guard let d = try PropertyListSerialization.propertyList(from: reply, format: nil) as? [String: Any] else { throw USBMuxError.malformed }
        return d
    }

    static func devices() throws -> [USBDevice] {
        let fd = try open()
        defer { close(fd) }
        let r = try request(fd, ["MessageType": "ListDevices"])
        let list = r["DeviceList"] as? [[String: Any]] ?? []
        return list.compactMap { e in
            guard let p = e["Properties"] as? [String: Any], (p["ConnectionType"] as? String) == "USB",
                  let id = e["DeviceID"] as? Int else { return nil }
            return USBDevice(id: id, productID: p["ProductID"] as? Int ?? 0, serial: p["SerialNumber"] as? String ?? "")
        }
    }

    /// Opens a stream to `port` on the phone. The returned fd is a plain byte stream.
    static func connect(device: Int, port: UInt16) throws -> Int32 {
        let fd = try open()
        do {
            let r = try request(fd, ["MessageType": "Connect", "DeviceID": device, "PortNumber": Int(port.bigEndian)])
            let n = r["Number"] as? Int ?? -1
            guard n == 0 else { throw USBMuxError.refused(n) }
            return fd
        } catch {
            close(fd)
            throw error
        }
    }
}

enum Socket {
    struct Closed: Error {}

    static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { raw in
            var off = 0
            while off < raw.count {
                let n = write(fd, raw.baseAddress! + off, raw.count - off)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw Closed() }
                off += n
            }
        }
    }

    static func readExact(_ fd: Int32, _ count: Int) throws -> Data {
        var d = Data(count: count)
        var off = 0
        try d.withUnsafeMutableBytes { raw in
            while off < count {
                let n = read(fd, raw.baseAddress! + off, count - off)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw Closed() }
                off += n
            }
        }
        return d
    }
}
