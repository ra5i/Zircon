import AVFoundation
import Foundation
import SwiftUI

@MainActor
final class RCModel: ObservableObject {
    enum State: Equatable {
        case searching, noDevice, notPaired, pairing, connecting, live, failed(String)
    }

    @Published var state: State = .searching
    @Published var deviceName = ""
    @Published var stats = Stats()
    @Published var showDiagnostics = false
    @Published var lastFrameAge: Double = 0

    struct Stats {
        var fps = 0.0, mbps = 0.0, rttMs = 0.0, width = 0, height = 0, keyframes = 0, decodeErrors = 0
        var phoneCaptures = 0, phoneFresh = 0, phoneDropped = 0
    }

    weak var screen: PhoneScreenNSView? {
        didSet {
            screenRenderer = screen?.display.sampleBufferRenderer
            needKeyframe = true
            session?.send(.keyframe)
        }
    }
    private var session: Session?
    private var device: USBDevice?
    private var retryTask: Task<Void, Never>?
    private var frameTimes: [CFTimeInterval] = []
    private var bytes: [(CFTimeInterval, Int)] = []
    private var lastFrame: CFTimeInterval = 0
    private var keyframes = 0
    private var decodeErrors = 0

    init() { start() }

    func start() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.session == nil, self.state != .pairing { await self.attempt() }
                self.tick()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func attempt() async {
        let devs = await Task.detached { (try? USBMux.devices()) ?? [] }.value
        guard let dev = devs.first(where: { $0.serial == device?.serial }) ?? devs.first else {
            device = nil
            state = .noDevice
            return
        }
        guard let ident = Identity.load() else { device = dev; state = .notPaired; return }
        if case .failed = state {} else if state != .notPaired { state = .connecting }
        do {
            let s = try await Task.detached { try Session(device: dev, identity: ident) }.value
            device = dev
            attach(s)
        } catch Session.Failure.notPaired {
            device = dev; state = .notPaired
        } catch {
            device = dev
            state = .failed(error.localizedDescription)
        }
    }

    private func attach(_ s: Session) {
        session = s
        deviceName = s.deviceName
        keyframes = 0; decodeErrors = 0; frameTimes = []; bytes = []
        screen?.display.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        s.onFormat = { [weak self] f in
            DispatchQueue.main.async {
                self?.screen?.setVideoSize(CGSize(width: f.width, height: f.height))
                self?.stats.width = f.width; self?.stats.height = f.height
                if let w = self?.screen?.window {
                    // Lock the phone image's aspect; the title bar sits above it.
                    let bar = w.frame.height - w.contentLayoutRect.height
                    w.contentAspectRatio = NSSize(width: CGFloat(f.width), height: CGFloat(f.height))
                    var fr = w.frame
                    fr.size.height = (fr.width * CGFloat(f.height) / CGFloat(f.width)) + bar
                    w.setFrame(fr, display: true, animate: false)
                }
            }
        }
        s.onFrame = { [weak self] sb, key in
            guard let self else { return }
            guard let renderer = self.screenRenderer else { return }
            if self.needKeyframe {
                guard key else { s.send(.keyframe); return }
                self.needKeyframe = false
            }
            if renderer.status == .failed {
                renderer.flush()
                self.needKeyframe = true
                s.send(.keyframe)
                DispatchQueue.main.async { self.decodeErrors += 1 }
                return
            }
            renderer.enqueue(sb)
            let n = CMSampleBufferGetTotalSampleSize(sb)
            DispatchQueue.main.async { self.frameArrived(bytes: n, key: key) }
        }
        s.onPong = { [weak self] rtt, phone in
            DispatchQueue.main.async {
                self?.stats.rttMs = rtt
                self?.stats.phoneCaptures = phone["captures"] as? Int ?? 0
                self?.stats.phoneFresh = phone["fresh"] as? Int ?? 0
                self?.stats.phoneDropped = phone["dropped"] as? Int ?? 0
            }
        }
        s.onEnd = { [weak self] err in
            DispatchQueue.main.async {
                guard let self, self.session === s else { return }
                self.session = nil
                self.screen?.display.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
                self.state = .failed(err?.localizedDescription ?? "Disconnected")
            }
        }
        screenRenderer = screen?.display.sampleBufferRenderer
        needKeyframe = true
        s.start()
        state = .live
    }

    nonisolated(unsafe) private var screenRenderer: AVSampleBufferVideoRenderer?
    nonisolated(unsafe) private var needKeyframe = true

    private func frameArrived(bytes n: Int, key: Bool) {
        let now = CACurrentMediaTime()
        lastFrame = now
        if key { keyframes += 1 }
        frameTimes.append(now)
        bytes.append((now, n))
    }

    private func tick() {
        let now = CACurrentMediaTime()
        frameTimes.removeAll { now - $0 > 1 }
        bytes.removeAll { now - $0.0 > 1 }
        stats.fps = Double(frameTimes.count)
        stats.mbps = Double(bytes.reduce(0) { $0 + $1.1 }) * 8 / 1e6
        stats.keyframes = keyframes
        stats.decodeErrors = decodeErrors
        lastFrameAge = lastFrame > 0 ? now - lastFrame : 0
    }

    func pair() {
        guard let dev = device else { return }
        state = .pairing
        Task {
            do {
                let ident = try Identity.create()
                try await Task.detached { try Pairing.pair(device: dev, identity: ident) }.value
                state = .connecting
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func disconnect() { session?.close() }

    func touch(_ phase: ZR.Phase, finger: UInt8, _ p: CGPoint, time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        session?.touch(phase, finger: finger, x: p.x, y: p.y, time: time)
    }
    func key(usage: UInt16, down: Bool) { session?.key(page: 7, usage: usage, down: down) }
    func releaseAll() { session?.send(.releaseAll) }

    func home() {
        session?.key(page: 0x0C, usage: 0x40, down: true)
        session?.key(page: 0x0C, usage: 0x40, down: false)
    }

    func appSwitcher() {
        guard let s = session else { return }
        s.key(page: 0x0C, usage: 0x40, down: true); s.key(page: 0x0C, usage: 0x40, down: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            s.key(page: 0x0C, usage: 0x40, down: true); s.key(page: 0x0C, usage: 0x40, down: false)
        }
    }
}
