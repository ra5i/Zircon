import CryptoKit
import Foundation

/// Zircon RC wire protocol 1. Mirrors phone/rcproto.h.
enum ZR {
    static let version: UInt8 = 1
    static let headerSize = 16
    static let tagSize = 16
    static let controlMax = 64 * 1024
    static let mediaMax = 8 * 1024 * 1024
    static let controlPort: UInt16 = 47101
    static let mediaPort: UInt16 = 47102

    enum Kind: UInt8 {
        case hello = 1, helloAck, error, releaseAll, auth, authOK, ping, pong
        case mediaOpen = 16, format, video, keyframe
        case touch = 32, key
    }

    enum Phase: UInt8 { case down = 0, move, up, cancel }

    struct Frame {
        let kind: UInt8
        let epoch: UInt32
        let seq: UInt32
        let payload: Data
    }

    static func header(_ kind: UInt8, epoch: UInt32, seq: UInt32, length: Int) -> Data {
        var d = Data([0x5A, 0x52, version, kind])
        d.appendBE(epoch); d.appendBE(seq); d.appendBE(UInt32(length))
        return d
    }

    static func frame(_ kind: Kind, epoch: UInt32 = 0, seq: UInt32 = 0, _ payload: Data = Data()) -> Data {
        header(kind.rawValue, epoch: epoch, seq: seq, length: payload.count) + payload
    }

    struct Malformed: Error {}

    static func parseHeader(_ h: Data, limit: Int) throws -> (kind: UInt8, epoch: UInt32, seq: UInt32, length: Int) {
        guard h.count == headerSize, h[h.startIndex] == 0x5A, h[h.startIndex + 1] == 0x52, h[h.startIndex + 2] == version else { throw Malformed() }
        let len = Int(h.be32(12))
        guard len <= limit else { throw Malformed() }
        return (h[h.startIndex + 3], h.be32(4), h.be32(8), len)
    }

    static func read(_ fd: Int32, limit: Int) throws -> Frame {
        let h = try Socket.readExact(fd, headerSize)
        let p = try parseHeader(h, limit: limit)
        return Frame(kind: p.kind, epoch: p.epoch, seq: p.seq, payload: p.length > 0 ? try Socket.readExact(fd, p.length) : Data())
    }

    static func mac(_ key: SymmetricKey, _ parts: Data...) -> Data {
        var h = HMAC<SHA256>(key: key)
        for p in parts { h.update(data: p) }
        return Data(h.finalize())
    }

    /// A control message signed with the session key: tag = HMAC(header with body length, body), truncated.
    static func signed(_ kind: Kind, epoch: UInt32, seq: UInt32, body: Data, key: SymmetricKey) -> Data {
        let tag = mac(key, header(kind.rawValue, epoch: epoch, seq: seq, length: body.count), body).prefix(tagSize)
        return header(kind.rawValue, epoch: epoch, seq: seq, length: body.count + tagSize) + body + tag
    }
}

extension Data {
    mutating func appendBE<T: FixedWidthInteger>(_ v: T) { Swift.withUnsafeBytes(of: v.bigEndian) { append(contentsOf: $0) } }
    func be16(_ o: Int) -> UInt16 { UInt16(self[startIndex + o]) << 8 | UInt16(self[startIndex + o + 1]) }
    func be32(_ o: Int) -> UInt32 { (0..<4).reduce(0) { $0 << 8 | UInt32(self[startIndex + o + $1]) } }
    func be64(_ o: Int) -> UInt64 { (0..<8).reduce(0) { $0 << 8 | UInt64(self[startIndex + o + $1]) } }
}
