import AudioToolbox
import CoreAudio
import Foundation
import os

struct Out: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

enum Outs {
    private static func addr(_ s: AudioObjectPropertySelector, _ sc: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: sc, mElement: kAudioObjectPropertyElementMain)
    }

    private static func text(_ id: AudioDeviceID, _ s: AudioObjectPropertySelector) -> String? {
        var a = addr(s), out: Unmanaged<CFString>?, n = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &out) == noErr else { return nil }
        return out?.takeRetainedValue() as String?
    }

    static func all() -> [Out] {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var a = addr(kAudioHardwarePropertyDevices), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(n) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var b = addr(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput), m: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &b, 0, nil, &m) == noErr, m > 0 else { return nil }
            var h = addr(kAudioDevicePropertyIsHidden), hid: UInt32 = 0, k: UInt32 = 4
            _ = AudioObjectGetPropertyData(id, &h, 0, nil, &k, &hid)
            guard hid == 0, let uid = text(id, kAudioDevicePropertyDeviceUID), let name = text(id, kAudioObjectPropertyName) else { return nil }
            return Out(id: id, uid: uid, name: name)
        }
    }

    static func watch(_ f: @escaping () -> Void) {
        var a = addr(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { _, _ in f() }
    }
}

final class Audio {
    private static let size = 1 << 16
    private var ring = [Int32](repeating: 0, count: size)
    private var rd = 0
    private var wr = 0
    private var run = false
    private var lead = 2000
    private var peak: Int16 = 0
    private var cut = 0
    private let lock = OSAllocatedUnfairLock()
    private var unit: AudioUnit?

    func play(_ uid: String?, wifi: Bool) -> Bool {
        stop()
        lead = wifi ? 5300 : 2000
        let dev = uid.flatMap { u in Outs.all().first { $0.uid == u } }
        var d = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                          componentSubType: dev == nil ? kAudioUnitSubType_DefaultOutput : kAudioUnitSubType_HALOutput,
                                          componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let c = AudioComponentFindNext(nil, &d) else { return false }
        var u: AudioUnit?
        guard AudioComponentInstanceNew(c, &u) == noErr, let u else { return false }
        if var id = dev?.id {
            AudioUnitSetProperty(u, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, 4)
        }
        var f = AudioStreamBasicDescription(mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM,
                                            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
        var cb = AURenderCallbackStruct(inputProc: pull, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        guard AudioUnitSetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, UInt32(MemoryLayout.size(ofValue: f))) == noErr,
              AudioUnitSetProperty(u, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, UInt32(MemoryLayout.size(ofValue: cb))) == noErr,
              AudioUnitInitialize(u) == noErr, AudioOutputUnitStart(u) == noErr else {
            AudioComponentInstanceDispose(u)
            return false
        }
        unit = u
        return true
    }

    func stop() {
        if let u = unit {
            AudioOutputUnitStop(u)
            AudioUnitUninitialize(u)
            AudioComponentInstanceDispose(u)
        }
        unit = nil
        lock.lock()
        rd = 0
        wr = 0
        run = false
        lock.unlock()
    }

    deinit { stop() }

    func feed(_ d: Data) {
        let n = d.count / 4
        guard n > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        d.withUnsafeBytes { raw in
            for i in 0..<n { ring[(wr + i) & (Self.size - 1)] = raw.loadUnaligned(fromByteOffset: i * 4, as: Int32.self) }
        }
        d.withUnsafeBytes { raw in
            for i in 0..<n {
                let v = raw.loadUnaligned(fromByteOffset: i * 4, as: Int16.self)
                peak = max(peak, v == .min ? .max : abs(v))
            }
        }
        wr += n
        if wr - rd > lead * 3 { rd = wr - lead } else if run, wr - rd > lead * 5 / 4 { rd += 12 }
        if !run, wr - rd >= lead { run = true }
    }

    func look() -> (ms: Int, peak: Double, cuts: Int) {
        lock.lock()
        defer { lock.unlock() }
        let p = Double(peak) / 32767
        peak = 0
        return ((wr - rd) * 1000 / 44100, p, cut)
    }

    var fill: Int {
        lock.lock()
        defer { lock.unlock() }
        return wr - rd
    }

    func take(_ out: UnsafeMutablePointer<Int32>, _ n: Int) {
        lock.lock()
        defer { lock.unlock() }
        let k = run ? min(n, wr - rd) : 0
        for i in 0..<k { out[i] = ring[(rd + i) & (Self.size - 1)] }
        for i in k..<n { out[i] = 0 }
        rd += k
        if k < n {
            if run { cut += 1 }
            run = false
        }
    }
}

private func pull(_ ref: UnsafeMutableRawPointer, _ fl: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ t: UnsafePointer<AudioTimeStamp>,
                  _ bus: UInt32, _ n: UInt32, _ list: UnsafeMutablePointer<AudioBufferList>?) -> OSStatus {
    guard let p = list?.pointee.mBuffers.mData else { return noErr }
    Unmanaged<Audio>.fromOpaque(ref).takeUnretainedValue().take(p.assumingMemoryBound(to: Int32.self), Int(n))
    return noErr
}
