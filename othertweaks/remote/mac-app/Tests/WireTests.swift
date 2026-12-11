import AppKit
import CryptoKit
import Foundation
import Testing
@testable import ZirconRC

@Test func headRoundTrip() throws {
    let f = ZR.frame(.tap, ep: 7, seq: 9, Data([1, 2, 3]))
    let h = try ZR.parse(f.prefix(16), max: ZR.cmax)
    #expect(h.kind == ZR.Kind.tap.rawValue && h.ep == 7 && h.seq == 9 && h.len == 3)
}

@Test func rejectsBad() {
    var f = ZR.frame(.ping, Data(count: 4))
    f[0] = 0x58
    #expect(throws: ZR.Bad.self) { try ZR.parse(f.prefix(16), max: 64) }
    var g = ZR.frame(.ping, Data(count: 4))
    g[2] = 1
    #expect(throws: ZR.Bad.self) { try ZR.parse(g.prefix(16), max: 64) }
    #expect(throws: ZR.Bad.self) { try ZR.parse(ZR.frame(.ping, Data(count: 100)).prefix(16), max: 64) }
}

@Test func matchesPhone() {
    let key = SymmetricKey(data: Data((0..<32).map { UInt8($0) }))
    let plain = Data((0..<32).map { UInt8($0 * 3) })
    let out = ZR.ctr(key, ep: 7, seq: 9, dir: 2, plain)
    #expect(out == Data(hex: "5073b2f873d2d405331479b9db832022f8b285a2a6ab6f22b5a7fba89b236565"))
    #expect(ZR.ctr(key, ep: 7, seq: 9, dir: 2, out) == plain)
    #expect(ZR.ctr(key, ep: 7, seq: 10, dir: 2, plain) != out)
}

@Test func signed() {
    let ring = ZR.Ring(SymmetricKey(data: Data(repeating: 1, count: 32)))
    let body = Data([0, 0, 0x80, 0, 0x40, 0])
    let m = ZR.sign(.tap, ep: 1, seq: 2, body: body, ring: ring)
    #expect(m.count == 16 + body.count + 16)
    #expect(m.dw(12) == UInt32(body.count + 16))
    let ct = m.subdata(in: 16 ..< 16 + body.count)
    #expect(ct != body)
    #expect(ZR.ctr(ring.ck, ep: 1, seq: 2, dir: 1, ct) == body)
    #expect(m.suffix(16) == ZR.tag(ring.sk, ZR.Kind.tap.rawValue, ep: 1, seq: 2, ct))
}

@Test func unseal() {
    let ring = ZR.Ring(SymmetricKey(data: Data(repeating: 2, count: 32)))
    let plain = Data((0..<200).map { UInt8($0) })
    let ct = ZR.ctr(ring.mk, ep: 4, seq: 5, dir: 2, plain)
    let t = ZR.tag(ring.sk, ZR.Kind.vid.rawValue, ep: 4, seq: 5, ct)
    let f = ZR.Frame(kind: ZR.Kind.vid.rawValue, ep: 4, seq: 5, body: ct + t)
    #expect(ZR.unseal(f, ring: ring) == plain)
    var bad = ct + t
    bad[3] ^= 1
    #expect(ZR.unseal(ZR.Frame(kind: f.kind, ep: 4, seq: 5, body: bad), ring: ring) == nil)
    #expect(ZR.unseal(ZR.Frame(kind: f.kind, ep: 4, seq: 6, body: ct + t), ring: ring) == nil)
}

@MainActor @Test func mapping() {
    let v = ScreenView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))
    v.fit(CGSize(width: 1284, height: 2778))
    let r = v.area
    #expect(abs(r.height - 600) < 0.001 && abs(r.midX - 300) < 0.001)
    #expect(v.norm(CGPoint(x: 10, y: 300)) == nil)
    let c = v.norm(CGPoint(x: 300, y: 300))!
    #expect(abs(c.x - 0.5) < 1e-9 && abs(c.y - 0.5) < 1e-9)
    let top = v.norm(CGPoint(x: r.minX, y: r.maxY))!
    #expect(top.x == 0 && top.y == 0)
}

private extension Data {
    init(hex: String) {
        var d = Data()
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            d.append(UInt8(hex[i..<j], radix: 16)!)
            i = j
        }
        self = d
    }
}

@Test func flickSpeed() {
    let h = [(t: 1.0, p: CGPoint(x: 0.5, y: 0.8)), (t: 1.05, p: CGPoint(x: 0.5, y: 0.7))]
    #expect(abs(ScreenView.speed(h, now: 1.06).dy + 2) < 0.001)
    #expect(ScreenView.speed(h, now: 1.5) == .zero)
}

@Test func soundRing() {
    let a = Audio()
    var out = [Int32](repeating: 9, count: 512)
    a.take(&out, 512)
    #expect(out.allSatisfy { $0 == 0 })
    for k in 0..<4 {
        let b = [Int32](repeating: Int32(k + 1), count: 512)
        a.feed(b.withUnsafeBytes { Data($0) })
    }
    a.take(&out, 512)
    #expect(out.allSatisfy { $0 == 1 })
    #expect(a.fill == 1536)
}
