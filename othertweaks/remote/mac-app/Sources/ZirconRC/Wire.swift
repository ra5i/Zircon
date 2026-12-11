import CommonCrypto
import CryptoKit
import Foundation

enum ZR {
    static let ver: UInt8 = 2
    static let hsize = 16
    static let tsize = 16
    static let cmax = 64 * 1024
    static let mmax = 8 * 1024 * 1024
    static let cport: UInt16 = 47101
    static let mport: UInt16 = 47102
    static let svc = "_zrc._tcp."

    enum Kind: UInt8 {
        case hello = 1, ack, err, rel, auth, ok, ping, pong
        case open = 16, fmt, vid, key, mode, snd, idle, air
        case tap = 32, kbd
        case ask = 48
    }

    enum Phase: UInt8 { case down = 0, move, up, cancel }

    struct Frame {
        let kind: UInt8
        let ep: UInt32
        let seq: UInt32
        let body: Data
    }

    struct Bad: Error {}

    struct Ring {
        let sk: SymmetricKey
        let ck: SymmetricKey
        let mk: SymmetricKey

        init(_ sk: SymmetricKey) {
            self.sk = sk
            ck = SymmetricKey(data: ZR.hmac(sk, Data("zrc-enc-ctl".utf8)))
            mk = SymmetricKey(data: ZR.hmac(sk, Data("zrc-enc-med".utf8)))
        }
    }

    static func head(_ kind: UInt8, ep: UInt32, seq: UInt32, len: Int) -> Data {
        var d = Data([0x5A, 0x52, ver, kind])
        d.put(ep)
        d.put(seq)
        d.put(UInt32(len))
        return d
    }

    static func frame(_ kind: Kind, ep: UInt32 = 0, seq: UInt32 = 0, _ body: Data = Data()) -> Data {
        head(kind.rawValue, ep: ep, seq: seq, len: body.count) + body
    }

    static func parse(_ h: Data, max: Int) throws -> (kind: UInt8, ep: UInt32, seq: UInt32, len: Int) {
        let s = h.startIndex
        guard h.count == hsize, h[s] == 0x5A, h[s + 1] == 0x52, h[s + 2] == ver else { throw Bad() }
        let n = Int(h.dw(12))
        guard n <= max else { throw Bad() }
        return (h[s + 3], h.dw(4), h.dw(8), n)
    }

    static func read(_ fd: Int32, max: Int) throws -> Frame {
        let h = try Sock.get(fd, hsize)
        let p = try parse(h, max: max)
        return Frame(kind: p.kind, ep: p.ep, seq: p.seq, body: p.len > 0 ? try Sock.get(fd, p.len) : Data())
    }

    static func hmac(_ key: SymmetricKey, _ parts: Data...) -> Data {
        var h = HMAC<SHA256>(key: key)
        for p in parts { h.update(data: p) }
        return Data(h.finalize())
    }

    static func ctr(_ key: SymmetricKey, ep: UInt32, seq: UInt32, dir: UInt8, _ data: Data) -> Data {
        guard !data.isEmpty else { return data }
        var iv = Data()
        iv.put(ep)
        iv.put(seq)
        iv.append(dir)
        iv.append(Data(count: 7))
        var out = Data(count: data.count)
        let n = data.count
        key.withUnsafeBytes { k in
            iv.withUnsafeBytes { v in
                var c: CCCryptorRef?
                let r = CCCryptorCreateWithMode(CCOperation(kCCEncrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES),
                                                CCPadding(ccNoPadding), v.baseAddress, k.baseAddress, 32, nil, 0, 0,
                                                CCModeOptions(kCCModeOptionCTR_BE), &c)
                precondition(r == kCCSuccess)
                var moved = 0
                data.withUnsafeBytes { i in
                    out.withUnsafeMutableBytes { o in
                        _ = CCCryptorUpdate(c, i.baseAddress, n, o.baseAddress, n, &moved)
                    }
                }
                CCCryptorRelease(c)
            }
        }
        return out
    }

    static func tag(_ key: SymmetricKey, _ kind: UInt8, ep: UInt32, seq: UInt32, _ body: Data) -> Data {
        hmac(key, head(kind, ep: ep, seq: seq, len: body.count), body).prefix(tsize)
    }

    static func same(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    static func sign(_ kind: Kind, ep: UInt32, seq: UInt32, body: Data, ring: Ring) -> Data {
        let ct = ctr(ring.ck, ep: ep, seq: seq, dir: 1, body)
        let t = tag(ring.sk, kind.rawValue, ep: ep, seq: seq, ct)
        return head(kind.rawValue, ep: ep, seq: seq, len: ct.count + tsize) + ct + t
    }

    static func unseal(_ f: Frame, ring: Ring) -> Data? {
        guard f.body.count >= tsize else { return nil }
        let ct = f.body.prefix(f.body.count - tsize)
        guard same(f.body.suffix(tsize), tag(ring.sk, f.kind, ep: f.ep, seq: f.seq, Data(ct))) else { return nil }
        return ctr(ring.mk, ep: f.ep, seq: f.seq, dir: 2, Data(ct))
    }
}

extension Data {
    mutating func put<T: FixedWidthInteger>(_ v: T) {
        Swift.withUnsafeBytes(of: v.bigEndian) { append(contentsOf: $0) }
    }

    func wd(_ o: Int) -> UInt16 { UInt16(self[startIndex + o]) << 8 | UInt16(self[startIndex + o + 1]) }
    func dw(_ o: Int) -> UInt32 { (0..<4).reduce(0) { $0 << 8 | UInt32(self[startIndex + o + $1]) } }
    func qw(_ o: Int) -> UInt64 { (0..<8).reduce(0) { $0 << 8 | UInt64(self[startIndex + o + $1]) } }
}
