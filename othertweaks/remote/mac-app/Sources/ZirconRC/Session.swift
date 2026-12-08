import CoreMedia
import CryptoKit
import Foundation

/// One authenticated Zircon RC session: a control stream (input, pings) and a media stream (video).
final class Session {
    enum Failure: Error, LocalizedError {
        case noService, notPaired, rejected, protocolMismatch, phone(String)
        var errorDescription: String? {
            switch self {
            case .noService: "Zircon RC is not answering on the iPhone"
            case .notPaired: "This Mac is not paired with the iPhone"
            case .rejected: "The iPhone rejected this Mac's pairing key"
            case .protocolMismatch: "The iPhone runs a different Zircon RC version"
            case .phone(let s): s
            }
        }
    }

    struct VideoFormat { let description: CMVideoFormatDescription; let width: Int; let height: Int }

    let deviceName: String
    let epoch: UInt32
    private let control: Int32
    private let media: Int32
    private let key: SymmetricKey
    private var seq: UInt32 = 0
    private let sendLock = NSLock()
    private var closed = false

    var onFormat: ((VideoFormat) -> Void)?
    var onFrame: ((CMSampleBuffer, Bool) -> Void)?
    var onPong: ((Double, [String: Any]) -> Void)?
    var onEnd: ((Error?) -> Void)?

    init(device: USBDevice, identity: Identity) throws {
        let c: Int32
        do { c = try USBMux.connect(device: device.id, port: ZR.controlPort) } catch USBMuxError.refused(3) { throw Failure.noService }
        var tv = timeval(tv_sec: 8, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        do {
            var nc = Data(count: 32)
            _ = nc.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
            let cid = Data(identity.clientID.utf8)
            try Socket.writeAll(c, ZR.frame(.hello, cid + nc))
            let ack = try ZR.read(c, limit: ZR.controlMax)
            guard ack.kind == ZR.Kind.helloAck.rawValue, ack.payload.count >= 33 else { throw Failure.protocolMismatch }
            if ack.payload[ack.payload.startIndex] == 1 { throw Failure.notPaired }
            let np = ack.payload.subdata(in: ack.payload.startIndex + 1 ..< ack.payload.startIndex + 33)
            deviceName = String(decoding: ack.payload.suffix(from: ack.payload.startIndex + 33), as: UTF8.self)
            try Socket.writeAll(c, ZR.frame(.auth, ZR.mac(identity.key, Data("zrc-auth-mac".utf8), nc, np, cid)))
            let ok = try ZR.read(c, limit: ZR.controlMax)
            guard ok.kind == ZR.Kind.authOK.rawValue, ok.payload.count == 36,
                  ok.payload.prefix(32) == ZR.mac(identity.key, Data("zrc-auth-phone".utf8), nc, np) else { throw Failure.rejected }
            epoch = ok.payload.be32(32)
            key = SymmetricKey(data: ZR.mac(identity.key, Data("zrc-session".utf8), nc, np))
            let m = try USBMux.connect(device: device.id, port: ZR.mediaPort)
            var e = Data(); e.appendBE(epoch)
            try Socket.writeAll(m, ZR.frame(.mediaOpen, e + ZR.mac(key, Data("zrc-media".utf8), e)))
            media = m
        } catch {
            Darwin.close(c)
            throw error
        }
        control = c
        tv = timeval(tv_sec: 0, tv_usec: 0)
        setsockopt(control, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var big: Int32 = 8 << 20
        setsockopt(media, SOL_SOCKET, SO_RCVBUF, &big, socklen_t(MemoryLayout<Int32>.size))
    }

    func start() {
        let t1 = Thread { [weak self] in self?.mediaLoop() }
        t1.qualityOfService = .userInteractive
        t1.name = "zircon-rc.media"
        t1.start()
        let t2 = Thread { [weak self] in self?.controlLoop() }
        t2.qualityOfService = .userInteractive
        t2.start()
        let t3 = Thread { [weak self] in
            while let s = self, !s.isClosed {
                var t = Data(); t.appendBE(UInt64(DispatchTime.now().uptimeNanoseconds / 1000))
                s.send(.ping, t)
                Thread.sleep(forTimeInterval: 1)
            }
        }
        t3.start()
    }

    var isClosed: Bool { sendLock.lock(); defer { sendLock.unlock() }; return closed }

    func send(_ kind: ZR.Kind, _ body: Data = Data()) {
        sendLock.lock()
        defer { sendLock.unlock() }
        guard !closed else { return }
        seq += 1
        do { try Socket.writeAll(control, ZR.signed(kind, epoch: epoch, seq: seq, body: body, key: key)) } catch { }
    }

    /// `time` is the event's system uptime in seconds (NSEvent.timestamp); the phone replays its spacing.
    func touch(_ phase: ZR.Phase, finger: UInt8, x: Double, y: Double, time: TimeInterval) {
        var d = Data([phase.rawValue, finger])
        d.appendBE(UInt16((min(max(x, 0), 1) * 65535).rounded()))
        d.appendBE(UInt16((min(max(y, 0), 1) * 65535).rounded()))
        d.appendBE(UInt32(truncatingIfNeeded: UInt64(time * 1_000_000)))
        send(.touch, d)
    }

    func key(page: UInt16, usage: UInt16, down: Bool) {
        var d = Data(); d.appendBE(page); d.appendBE(usage); d.append(down ? 1 : 0)
        send(.key, d)
    }

    func close(_ error: Error? = nil) {
        sendLock.lock()
        let was = closed
        if !was {
            seq += 1
            try? Socket.writeAll(control, ZR.signed(.releaseAll, epoch: epoch, seq: seq, body: Data(), key: key))
            closed = true
        }
        sendLock.unlock()
        guard !was else { return }
        shutdown(control, SHUT_RDWR); shutdown(media, SHUT_RDWR)
        Darwin.close(control); Darwin.close(media)
        onEnd?(error)
    }

    private func controlLoop() {
        while !isClosed {
            guard let f = try? ZR.read(control, limit: ZR.controlMax) else { close(Failure.phone("The iPhone ended the session")); return }
            if f.kind == ZR.Kind.pong.rawValue, f.payload.count >= 16 {
                let sent = Double(f.payload.be64(0)) / 1000
                let rtt = Double(DispatchTime.now().uptimeNanoseconds / 1000) / 1000 - sent
                let stats = (try? JSONSerialization.jsonObject(with: f.payload.suffix(from: f.payload.startIndex + 16))) as? [String: Any] ?? [:]
                onPong?(rtt, stats)
            } else if f.kind == ZR.Kind.error.rawValue {
                close(Failure.phone(String(decoding: f.payload, as: UTF8.self) == "stopped on phone" ? "Control was stopped on the iPhone" : "The iPhone ended the session"))
                return
            }
        }
    }

    private func mediaLoop() {
        var format: CMVideoFormatDescription?
        while !isClosed {
            guard let f = try? ZR.read(media, limit: ZR.mediaMax) else { close(Failure.phone("The video stream stopped")); return }
            switch f.kind {
            case ZR.Kind.format.rawValue:
                guard let (fmt, w, h) = Self.parseFormat(f.payload) else { continue }
                format = fmt
                onFormat?(VideoFormat(description: fmt, width: w, height: h))
            case ZR.Kind.video.rawValue:
                guard let fmt = format, f.payload.count > 16, let sb = Self.sample(f.payload.suffix(from: f.payload.startIndex + 16), format: fmt) else { continue }
                onFrame?(sb, f.payload[f.payload.startIndex] == 1)
            case ZR.Kind.error.rawValue:
                close(Failure.phone("The iPhone refused the video stream")); return
            default: continue
            }
        }
    }

    static func parseFormat(_ p: Data) -> (CMVideoFormatDescription, Int, Int)? {
        guard p.count >= 6 else { return nil }
        let w = Int(p.be16(0)), h = Int(p.be16(2)), hevc = p[p.startIndex + 4] == 1, n = Int(p[p.startIndex + 5])
        var sets: [Data] = []
        var o = 6
        for _ in 0..<n {
            guard o + 2 <= p.count else { return nil }
            let l = Int(p.be16(o)); o += 2
            guard o + l <= p.count else { return nil }
            sets.append(p.subdata(in: p.startIndex + o ..< p.startIndex + o + l)); o += l
        }
        guard !sets.isEmpty else { return nil }
        var fmt: CMFormatDescription?
        let ptrs = sets.map { d -> UnsafePointer<UInt8> in
            let b = UnsafeMutablePointer<UInt8>.allocate(capacity: d.count)
            d.copyBytes(to: b, count: d.count)
            return UnsafePointer(b)
        }
        defer { ptrs.forEach { UnsafeMutablePointer(mutating: $0).deallocate() } }
        let sizes = sets.map(\.count)
        let st = hevc
            ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: n, parameterSetPointers: ptrs, parameterSetSizes: sizes, nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &fmt)
            : CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: n, parameterSetPointers: ptrs, parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &fmt)
        guard st == noErr, let f = fmt else { return nil }
        return (f, w, h)
    }

    static func sample(_ data: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: data.count, blockAllocator: nil,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: data.count, flags: 0, blockBufferOut: &block) == noErr,
              let b = block else { return nil }
        let ok = data.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: b, offsetIntoDestination: 0, dataLength: data.count) }
        guard ok == noErr else { return nil }
        var sb: CMSampleBuffer?
        var size = data.count
        guard CMSampleBufferCreateReady(allocator: nil, dataBuffer: b, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0,
                                        sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sb) == noErr,
              let s = sb else { return nil }
        if let att = CMSampleBufferGetSampleAttachmentsArray(s, createIfNecessary: true), CFArrayGetCount(att) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(att, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return s
    }
}
