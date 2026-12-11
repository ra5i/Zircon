import AVFoundation
import Foundation
import SwiftUI

@MainActor
final class Model: ObservableObject {
    enum Tab: Hashable { case usb, wifi }

    enum State: Equatable {
        case looking, nodev, nopair, pairing, joining, idle, off(String), live, fail(String)
    }

    struct Stats {
        var fps = 0.0, mbps = 0.0, rtt = 0.0, w = 0, h = 0, keys = 0, errs = 0
        var cap = 0, fresh = 0, drop = 0
    }

    @Published var tab = UserDefaults.standard.string(forKey: "tab") == "wifi" ? Tab.wifi : Tab.usb
    @Published var st = UserDefaults.standard.string(forKey: "tab") == "wifi" ? State.idle : State.looking
    @Published var name = ""
    @Published var via = ""
    @Published var stat = Stats()
    @Published var diag = false
    @Published var age = 0.0
    @Published var peers = [Peer]()
    @Published var busy = false
    @Published var done = false
    @Published var deny = false

    weak var screen: ScreenView? {
        didSet {
            rend = screen?.vid.sampleBufferRenderer
            need = true
            sess?.send(.key)
        }
    }

    private var sess: Sess?
    private var peer: Peer?
    private var tries = 0
    private var gen = 0
    private var work = false
    private var dev: USBDevice?
    private var loop: Task<Void, Never>?
    private var finder: Finder?
    private var times: [CFTimeInterval] = []
    private var sizes: [(CFTimeInterval, Int)] = []
    private var lastf: CFTimeInterval = 0
    private var nkey = 0
    private var nerr = 0
    nonisolated(unsafe) private var rend: AVSampleBufferVideoRenderer?
    nonisolated(unsafe) private var need = true

    init() { start() }

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.step()
                self.tick()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func step() async {
        guard sess == nil, !work, st != .pairing else { return }
        if case .off = st { return }
        if tab == .usb {
            await scan()
        } else if let p = peer, tries > 0, case .fail = st {
            tries -= 1
            link(p)
        }
    }

    func pick(_ t: Tab) {
        guard t != tab, st != .pairing else { return }
        gen += 1
        work = false
        peer = nil
        finder?.halt()
        finder = nil
        busy = false
        done = false
        peers = []
        tab = t
        st = t == .usb ? .looking : .idle
        UserDefaults.standard.set(t == .wifi ? "wifi" : "usb", forKey: "tab")
        close()
    }

    private func close() {
        guard let s = sess else { return }
        sess = nil
        s.stop()
        wipe()
    }

    private func wipe() {
        screen?.vid.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }

    private func scan() async {
        let g = gen
        let all = await Task.detached { (try? USBMux.devs()) ?? [] }.value
        guard g == gen else { return }
        guard let d = all.first(where: { $0.serial == dev?.serial }) ?? all.first else {
            dev = nil
            st = .nodev
            return
        }
        dev = d
        guard let me = Ident.load() else { st = .nopair; return }
        if case .fail = st {} else if st != .nopair { st = .joining }
        do {
            let s = try await Task.detached { try Sess(via: .usb(d), ident: me) }.value
            guard g == gen else { s.stop(); return }
            live(s)
        } catch {
            guard g == gen else { return }
            fail(error)
        }
    }

    private func fail(_ e: Error) {
        if case Sess.Fail.nopair = e {
            st = .nopair
            peer = nil
        } else if case Sess.Fail.halted(let m) = e {
            st = .off(m)
            peer = nil
        } else {
            st = .fail(e.localizedDescription)
        }
    }

    var more: Bool { peer != nil && tries > 0 }

    func again() {
        st = tab == .usb ? .looking : .idle
    }

    func seek() {
        guard tab == .wifi, !busy, !work else { return }
        finder?.halt()
        peers = []
        busy = true
        done = false
        deny = false
        peer = nil
        st = .idle
        let f = Finder()
        finder = f
        f.run(hit: { [weak self] p in
            Task { @MainActor in
                guard let self, self.finder === f, !self.peers.contains(p) else { return }
                self.peers.append(p)
            }
        }, done: { [weak self] denied in
            Task { @MainActor in
                guard let self, self.finder === f else { return }
                self.busy = false
                self.done = true
                self.deny = denied && self.peers.isEmpty
            }
        })
    }

    func join(_ p: Peer) {
        guard tab == .wifi, sess == nil, !work else { return }
        tries = 0
        link(p)
    }

    private func link(_ p: Peer) {
        guard let me = Ident.load() else { st = .nopair; return }
        finder?.halt()
        finder = nil
        busy = false
        peer = p
        st = .joining
        work = true
        let g = gen
        Task {
            do {
                let s = try await Task.detached { try Sess(via: .net(p), ident: me) }.value
                guard g == gen else { s.stop(); return }
                work = false
                tries = 5
                live(s)
            } catch {
                guard g == gen else { return }
                work = false
                fail(error)
            }
        }
    }

    private func live(_ s: Sess) {
        sess = s
        name = s.name
        via = s.wifi ? "Wi-Fi" : "USB"
        nkey = 0
        nerr = 0
        times = []
        sizes = []
        wipe()
        lastf = CACurrentMediaTime()
        s.onfmt = { [weak self] f in
            DispatchQueue.main.async {
                self?.screen?.fit(CGSize(width: f.w, height: f.h))
                self?.stat.w = f.w
                self?.stat.h = f.h
                if let w = self?.screen?.window {
                    let bar = w.frame.height - w.contentLayoutRect.height
                    w.contentAspectRatio = NSSize(width: CGFloat(f.w), height: CGFloat(f.h))
                    var fr = w.frame
                    fr.size.height = (fr.width * CGFloat(f.h) / CGFloat(f.w)) + bar
                    w.setFrame(fr, display: true, animate: false)
                }
            }
        }
        s.onvid = { [weak self, weak s] sb, key in
            guard let self, let s, let r = self.rend else { return }
            if self.need {
                guard key else { s.send(.key); return }
                self.need = false
            }
            if r.status == .failed {
                r.flush()
                self.need = true
                s.send(.key)
                DispatchQueue.main.async { self.nerr += 1 }
                return
            }
            r.enqueue(sb)
            let n = CMSampleBufferGetTotalSampleSize(sb)
            DispatchQueue.main.async { self.got(n, key) }
        }
        s.onpong = { [weak self] rtt, js in
            DispatchQueue.main.async {
                self?.stat.rtt = rtt
                self?.stat.cap = js["captures"] as? Int ?? 0
                self?.stat.fresh = js["fresh"] as? Int ?? 0
                self?.stat.drop = js["dropped"] as? Int ?? 0
            }
        }
        s.onend = { [weak self, weak s] err in
            DispatchQueue.main.async {
                guard let self, let s, self.sess === s else { return }
                self.sess = nil
                self.wipe()
                self.peers = []
                self.done = false
                self.fail(err ?? Sess.Fail.halted("Disconnected"))
            }
        }
        rend = screen?.vid.sampleBufferRenderer
        need = true
        s.go()
        st = .live
    }

    private func got(_ n: Int, _ key: Bool) {
        let now = CACurrentMediaTime()
        lastf = now
        if key { nkey += 1 }
        times.append(now)
        sizes.append((now, n))
    }

    private func tick() {
        let now = CACurrentMediaTime()
        times.removeAll { now - $0 > 1 }
        sizes.removeAll { now - $0.0 > 1 }
        stat.fps = Double(times.count)
        stat.mbps = Double(sizes.reduce(0) { $0 + $1.1 }) * 8 / 1e6
        stat.keys = nkey
        stat.errs = nerr
        age = lastf > 0 ? now - lastf : 0
    }

    func pair() {
        guard let d = dev else { return }
        st = .pairing
        Task {
            do {
                let me = try Ident.make()
                try await Task.detached { try Pairing.pair(device: d, ident: me) }.value
                st = .joining
            } catch {
                st = .fail(error.localizedDescription)
            }
        }
    }

    func leave() { sess?.stop() }

    func tap(_ ph: ZR.Phase, id: UInt8, _ p: CGPoint, at: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        sess?.tap(ph, id: id, x: p.x, y: p.y, at: at)
    }

    func key(use: UInt16, down: Bool) { sess?.key(page: 7, use: use, down: down) }
    func relall() { sess?.send(.rel) }

    func home() {
        sess?.key(page: 0x0C, use: 0x40, down: true)
        sess?.key(page: 0x0C, use: 0x40, down: false)
    }

    func apps() {
        guard let s = sess else { return }
        s.key(page: 0x0C, use: 0x40, down: true)
        s.key(page: 0x0C, use: 0x40, down: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            s.key(page: 0x0C, use: 0x40, down: true)
            s.key(page: 0x0C, use: 0x40, down: false)
        }
    }
}
