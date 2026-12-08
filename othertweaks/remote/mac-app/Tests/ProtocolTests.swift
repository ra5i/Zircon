import CryptoKit
import Foundation
import Testing
@testable import ZirconRC

@Test func headerRoundTrip() throws {
    let f = ZR.frame(.touch, epoch: 7, seq: 9, Data([1, 2, 3]))
    let h = try ZR.parseHeader(f.prefix(16), limit: ZR.controlMax)
    #expect(h.kind == ZR.Kind.touch.rawValue && h.epoch == 7 && h.seq == 9 && h.length == 3)
}

@Test func rejectsBadMagicVersionAndSize() {
    var f = ZR.frame(.ping, Data(count: 4))
    f[0] = 0x58
    #expect(throws: ZR.Malformed.self) { try ZR.parseHeader(f.prefix(16), limit: 64) }
    var g = ZR.frame(.ping, Data(count: 4)); g[2] = 2
    #expect(throws: ZR.Malformed.self) { try ZR.parseHeader(g.prefix(16), limit: 64) }
    #expect(throws: ZR.Malformed.self) { try ZR.parseHeader(ZR.frame(.ping, Data(count: 100)).prefix(16), limit: 64) }
}

/// The tag must match what the phone computes: HMAC over the header carrying the body length, then the body.
@Test func signedMessageTag() {
    let key = SymmetricKey(data: Data(repeating: 1, count: 32))
    let body = Data([0, 0, 0x80, 0, 0x40, 0])
    let m = ZR.signed(.touch, epoch: 1, seq: 2, body: body, key: key)
    #expect(m.count == 16 + body.count + 16)
    #expect(m.be32(12) == UInt32(body.count + 16))
    let expect = ZR.mac(key, ZR.header(ZR.Kind.touch.rawValue, epoch: 1, seq: 2, length: body.count), body).prefix(16)
    #expect(m.suffix(16) == expect)
}

@MainActor @Test func pointMappingRespectsLetterbox() {
    let v = PhoneScreenNSView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))
    v.setVideoSize(CGSize(width: 1284, height: 2778))
    let r = v.contentRect
    #expect(abs(r.height - 600) < 0.001 && abs(r.midX - 300) < 0.001)
    #expect(v.normalized(CGPoint(x: 10, y: 300)) == nil)                     // left letterbox: no touch
    let c = v.normalized(CGPoint(x: 300, y: 300))!
    #expect(abs(c.x - 0.5) < 1e-9 && abs(c.y - 0.5) < 1e-9)
    let top = v.normalized(CGPoint(x: r.minX, y: r.maxY))!                   // AppKit y up → phone y down
    #expect(top.x == 0 && top.y == 0)
}
