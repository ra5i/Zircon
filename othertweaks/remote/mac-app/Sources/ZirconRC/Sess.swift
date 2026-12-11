import CoreMedia
import CryptoKit
import Foundation

final class Sess {
    enum Fail: Error, LocalizedError {
        case nosvc, nopair, denied, old, halted(String), phone(String)

        var errorDescription: String? {
            switch self {
            case .nosvc: "Zircon RC is not answering on the iPhone"
            case .nopair: "This Mac is not paired with the iPhone"
            case .denied: "The iPhone rejected this Mac's pairing key"
            case .old: "The iPhone did not answer, or runs a different Zircon RC version"
            case .halted(let s): s
            case .phone(let s): s
            }
        }
    }

    struct Fmt {
        let desc: CMVideoFormatDescription
        let w: Int
        let h: Int
    }

    let name: String
    let ep: UInt32
    let wifi: Bool
    private let ctl: Int32
    private let med: Int32
    private let ring: ZR.Ring
    private var seq: UInt32 = 0
    private let lock = NSLock()
    private let out = DispatchQueue(label: "zrc.out", qos: .userInteractive)
    private var shut = false

    var onfmt: ((Fmt) -> Void)?
    var onvid: ((CMSampleBuffer, Bool) -> Void)?
    var onsnd: ((Data) -> Void)?
    var onair: ((Data) -> Void)?
    var onpong: ((Double, [String: Any]) -> Void)?
    var onend: ((Error?) -> Void)?

    init(via: Via, ident: Ident) throws {
        var net = false
        if case .net = via { net = true }
        wifi = net
        let c: Int32
        do { c = try via.open(ZR.cport) } catch LinkError.refused(3) { throw Fail.nosvc }
        Sock.wait(c, secs: 8)
        do {
            var nc = Data(count: 32)
            _ = nc.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
            let cid = Data(ident.id.utf8)
            try Sock.put(c, ZR.frame(.hello, cid + nc))
            guard let ack = try? ZR.read(c, max: ZR.cmax), ack.kind == ZR.Kind.ack.rawValue, ack.body.count >= 33 else { throw Fail.old }
            if ack.body[ack.body.startIndex] == 1 { throw Fail.nopair }
            let s = ack.body.startIndex
            let np = ack.body.subdata(in: s + 1 ..< s + 33)
            name = String(decoding: ack.body.suffix(from: s + 33), as: UTF8.self)
            try Sock.put(c, ZR.frame(.auth, ZR.hmac(ident.key, Data("zrc-auth-mac".utf8), nc, np, cid)))
            let ok = try ZR.read(c, max: ZR.cmax)
            guard ok.kind == ZR.Kind.ok.rawValue, ok.body.count == 36,
                  ok.body.prefix(32) == ZR.hmac(ident.key, Data("zrc-auth-phone".utf8), nc, np) else { throw Fail.denied }
            ep = ok.body.dw(32)
            ring = ZR.Ring(SymmetricKey(data: ZR.hmac(ident.key, Data("zrc-session".utf8), nc, np)))
            let m = try via.open(ZR.mport)
            var e = Data()
            e.put(ep)
            try Sock.put(m, ZR.frame(.open, e + ZR.hmac(ring.sk, Data("zrc-media".utf8), e)))
            med = m
        } catch {
            Darwin.close(c)
            throw error
        }
        ctl = c
        Sock.wait(ctl, secs: 6)
        Sock.limit(ctl, secs: 4)
        Sock.wait(med, secs: 0)
        var big: Int32 = 8 << 20
        setsockopt(med, SOL_SOCKET, SO_RCVBUF, &big, socklen_t(MemoryLayout<Int32>.size))
    }

    func go() {
        let a = Thread { [weak self] in self?.mloop() }
        a.qualityOfService = .userInteractive
        a.name = "zircon-rc.media"
        a.start()
        let b = Thread { [weak self] in self?.cloop() }
        b.qualityOfService = .userInteractive
        b.start()
        let c = Thread { [weak self] in
            while let s = self, !s.over {
                var t = Data()
                t.put(UInt64(DispatchTime.now().uptimeNanoseconds / 1000))
                s.send(.ping, t)
                Thread.sleep(forTimeInterval: 1)
            }
        }
        c.start()
    }

    var over: Bool {
        lock.lock()
        defer { lock.unlock() }
        return shut
    }

    func send(_ kind: ZR.Kind, _ body: Data = Data()) {
        out.async { [self] in
            guard !over else { return }
            seq += 1
            do { try Sock.put(ctl, ZR.sign(kind, ep: ep, seq: seq, body: body, ring: ring)) } catch {
                stop(Fail.phone("The connection to the iPhone was lost"))
            }
        }
    }

    func tap(_ ph: ZR.Phase, id: UInt8, x: Double, y: Double, at: TimeInterval) {
        var d = Data([ph.rawValue, id])
        d.put(UInt16((min(max(x, 0), 1) * 65535).rounded()))
        d.put(UInt16((min(max(y, 0), 1) * 65535).rounded()))
        d.put(UInt32(truncatingIfNeeded: UInt64(at * 1_000_000)))
        send(.tap, d)
    }

    func key(page: UInt16, use: UInt16, down: Bool) {
        var d = Data()
        d.put(page)
        d.put(use)
        d.append(down ? 1 : 0)
        send(.kbd, d)
    }

    func stop(_ err: Error? = nil) {
        lock.lock()
        let was = shut
        shut = true
        lock.unlock()
        guard !was else { return }
        shutdown(ctl, SHUT_RDWR)
        shutdown(med, SHUT_RDWR)
        onend?(err)
    }

    deinit {
        Darwin.close(ctl)
        Darwin.close(med)
    }

    private func cloop() {
        while !over {
            guard let f = try? ZR.read(ctl, max: ZR.cmax) else { stop(Fail.phone("The iPhone ended the session")); return }
            if f.kind == ZR.Kind.pong.rawValue, f.body.count >= 16 {
                let sent = Double(f.body.qw(0)) / 1000
                let rtt = Double(DispatchTime.now().uptimeNanoseconds / 1000) / 1000 - sent
                let js = (try? JSONSerialization.jsonObject(with: f.body.suffix(from: f.body.startIndex + 16))) as? [String: Any] ?? [:]
                onpong?(rtt, js)
            } else if f.kind == ZR.Kind.err.rawValue {
                switch String(decoding: f.body, as: UTF8.self) {
                case "stop": stop(Fail.halted("Control was stopped on the iPhone"))
                case "taken": stop(Fail.halted("Another Mac took over"))
                case "off": stop(Fail.halted("Hosting was turned off on the iPhone"))
                default: stop(Fail.phone("The iPhone ended the session"))
                }
                return
            }
        }
    }

    private func mloop() {
        var fmt: CMVideoFormatDescription?
        var last: UInt32 = 0
        while !over {
            guard let f = try? ZR.read(med, max: ZR.mmax) else {
                if !over { Thread.sleep(forTimeInterval: 1.5) }
                stop(Fail.phone("The video stream stopped"))
                return
            }
            if f.kind == ZR.Kind.err.rawValue { stop(Fail.phone("The iPhone refused the video stream")); return }
            guard [ZR.Kind.fmt, .vid, .snd, .air].contains(where: { $0.rawValue == f.kind }) else { continue }
            guard f.ep == ep, f.seq > last, let body = ZR.unseal(f, ring: ring) else {
                stop(Fail.phone("The video stream failed its check"))
                return
            }
            last = f.seq
            if f.kind == ZR.Kind.air.rawValue {
                onair?(body)
            } else if f.kind == ZR.Kind.snd.rawValue {
                onsnd?(body)
            } else if f.kind == ZR.Kind.fmt.rawValue {
                guard let (d, w, h) = Self.fmtof(body) else { continue }
                fmt = d
                onfmt?(Fmt(desc: d, w: w, h: h))
            } else {
                guard let d = fmt, body.count > 16, let sb = Self.smp(body.suffix(from: body.startIndex + 16), d) else { continue }
                onvid?(sb, body[body.startIndex] == 1)
            }
        }
    }

    static func fmtof(_ p: Data) -> (CMVideoFormatDescription, Int, Int)? {
        guard p.count >= 6 else { return nil }
        let w = Int(p.wd(0)), h = Int(p.wd(2)), hevc = p[p.startIndex + 4] == 1, n = Int(p[p.startIndex + 5])
        var sets: [Data] = []
        var o = 6
        for _ in 0..<n {
            guard o + 2 <= p.count else { return nil }
            let l = Int(p.wd(o))
            o += 2
            guard o + l <= p.count else { return nil }
            sets.append(p.subdata(in: p.startIndex + o ..< p.startIndex + o + l))
            o += l
        }
        guard !sets.isEmpty else { return nil }
        var out: CMFormatDescription?
        let ptrs = sets.map { d -> UnsafePointer<UInt8> in
            let b = UnsafeMutablePointer<UInt8>.allocate(capacity: d.count)
            d.copyBytes(to: b, count: d.count)
            return UnsafePointer(b)
        }
        defer { ptrs.forEach { UnsafeMutablePointer(mutating: $0).deallocate() } }
        let sizes = sets.map(\.count)
        let st = hevc
            ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: n, parameterSetPointers: ptrs, parameterSetSizes: sizes, nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &out)
            : CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: n, parameterSetPointers: ptrs, parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &out)
        guard st == noErr, let f = out else { return nil }
        return (f, w, h)
    }

    static func smp(_ data: Data, _ fmt: CMVideoFormatDescription) -> CMSampleBuffer? {
        var blk: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: data.count, blockAllocator: nil,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: data.count, flags: 0, blockBufferOut: &blk) == noErr,
              let b = blk else { return nil }
        let ok = data.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: b, offsetIntoDestination: 0, dataLength: data.count) }
        guard ok == noErr else { return nil }
        var sb: CMSampleBuffer?
        var size = data.count
        guard CMSampleBufferCreateReady(allocator: nil, dataBuffer: b, formatDescription: fmt, sampleCount: 1, sampleTimingEntryCount: 0,
                                        sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sb) == noErr,
              let s = sb else { return nil }
        if let att = CMSampleBufferGetSampleAttachmentsArray(s, createIfNecessary: true), CFArrayGetCount(att) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(att, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return s
    }
}
