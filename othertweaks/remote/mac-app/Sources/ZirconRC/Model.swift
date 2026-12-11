import AVFoundation
import Foundation
import SwiftUI

@MainActor
final class Model: ObservableObject {
    enum Tab: String { case show, usb, wifi }

    enum State: Equatable {
        case looking, nodev, nopair, pairing, joining, idle, off(String), live, fail(String)
    }

    struct Stats {
        var fps = 0.0, mbps = 0.0, rtt = 0.0, w = 0, h = 0, keys = 0, errs = 0
        var cap = 0, fresh = 0, drop = 0, skip = 0, rate = 0.0
        var snd = "Off"
    }

    @Published var tab = Tab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .usb
    @Published var st = ["wifi", "show"].contains(UserDefaults.standard.string(forKey: "tab")) ? State.idle : State.looking
    @Published var cast = false
    @Published var main = Outs.used()
    @Published var name = ""
    @Published var via = ""
    @Published var stat = Stats()
    @Published var outs = Outs.all()
    @Published var out = UserDefaults.standard.string(forKey: "out")
    @Published var mute = UserDefaults.standard.bool(forKey: "mute")
    @Published var mono = false
    @Published var age = 0.0
    @Published var peers = [Peer]()
    @Published var busy = false
    @Published var done = false
    @Published var deny = false
    @Published var typing = false
    @Published var tick_ = 0

    weak var screen: ScreenView? {
        didSet {
            rend = screen?.vid.sampleBufferRenderer
            need = true
            sess?.send(.key)
        }
    }

    private let audio = Audio()
    private var told: [UInt8] = []
    private var shape = CGSize.zero
    private var sess: Sess?
    private(set) var peer: Peer?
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

    init() {
        start()
        Outs.watch { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.outs = Outs.all()
                if self.out != nil { self.sound() }
            }
        }
    }

    var wire: Bool { tab == .usb }
    var find: Bool { tab == .wifi }

    func route(_ uid: String) {
        Outs.use(uid)
        main = Outs.used()
    }

    func choose(_ uid: String?) {
        out = uid
        UserDefaults.standard.set(uid, forKey: "out")
        mute = false
        UserDefaults.standard.set(false, forKey: "mute")
        sound()
        ask()
    }

    func hush() {
        mute.toggle()
        UserDefaults.standard.set(mute, forKey: "mute")
        sound()
        ask()
    }

    private func sound() {
        guard let s = sess, !mute else {
            audio.stop()
            return
        }
        mono = !audio.play(out, wifi: s.wifi)
    }

    private func ask() {
        guard let s = sess else { return }
        let m: [UInt8] = [s.wifi ? 1 : 0, mute ? 0 : 1]
        guard m != told else { return }
        told = m
        s.send(.mode, Data(m))
    }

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
        if tab == .show {
            let on = await Task.detached { Cast.ready() }.value
            if cast != on { cast = on }
            let d = Outs.used()
            if main != d { main = d }
            return
        }
        guard sess == nil, !work, st != .pairing else { return }
        if case .off = st { return }
        if tab == .usb, peer == nil { await scan() }
        if sess == nil, !work, find, let p = peer, tries > 0, case .fail = st {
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
        dev = nil
        st = t == .usb ? .looking : .idle
        UserDefaults.standard.set(t.rawValue, forKey: "tab")
        close()
    }

    private func close() {
        guard let s = sess else { return }
        sess = nil
        audio.stop()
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
        finder?.halt()
        finder = nil
        busy = false
        let key = await Ident.fetch()
        guard g == gen else { return }
        guard let me = key else { st = .nopair; return }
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
        guard tab == .wifi, !busy, !work, sess == nil else { return }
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
        finder?.halt()
        finder = nil
        busy = false
        peer = p
        st = .joining
        work = true
        let g = gen
        Task {
            let key = await Ident.fetch()
            guard g == gen else { return }
            guard let me = key else {
                work = false
                fail(Sess.Fail.nopair)
                return
            }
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
                let sz = CGSize(width: f.w, height: f.h)
                if let self, let w = self.screen?.window, self.shape == .zero || abs(self.shape.width * sz.height - sz.width * self.shape.height) > 4 * (sz.width + sz.height) {
                    self.shape = sz
                    if w.styleMask.contains(.fullScreen) { return }
                    let bar = w.frame.height - w.contentLayoutRect.height
                    let k = sz.height / sz.width
                    w.contentAspectRatio = sz
                    var fr = w.frame
                    let room = (w.screen ?? NSScreen.main)?.visibleFrame ?? fr
                    fr.size.width = min(fr.width, (room.height - bar) / k)
                    fr.size.height = fr.width * k + bar
                    fr.origin.y = max(room.minY, w.frame.maxY - fr.height)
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
                self?.stat.skip = js["skip"] as? Int ?? 0
                self?.stat.rate = Double(js["rate"] as? Int ?? 0) / 1e6
                if (js["rev"] as? Int ?? 0) >= 3 { self?.ask() }
            }
        }
        s.onend = { [weak self, weak s] err in
            DispatchQueue.main.async {
                guard let self, let s, self.sess === s else { return }
                self.sess = nil
                self.audio.stop()
                self.wipe()
                self.peers = []
                self.done = false
                self.fail(err ?? Sess.Fail.halted("Disconnected"))
            }
        }
        rend = screen?.vid.sampleBufferRenderer
        need = true
        told = []
        s.onsnd = { [weak self] d in self?.audio.feed(d) }
        s.go()
        st = .live
        sound()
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
        if sess != nil, !mute {
            let a = audio.look()
            stat.snd = (a.peak > 0 ? String(format: "Playing at %.0f%%", a.peak * 100) : "Silent") + ", \(a.ms) ms ahead, \(a.cuts) gaps"
        } else {
            stat.snd = "Off"
        }
        stat.keys = nkey
        stat.errs = nerr
        age = lastf > 0 ? now - lastf : 0
    }

    func pair() {
        guard let d = dev else { return }
        st = .pairing
        Task {
            do {
                let me = try await Task.detached { try Ident.make() }.value
                try await Task.detached { try Pairing.pair(device: d, ident: me) }.value
                st = .joining
            } catch {
                st = .fail(error.localizedDescription)
            }
        }
    }

    func leave() { sess?.stop() }

    func typed() {
        typing = true
    }

    func plain() {
        typing = false
    }

    func swipe(_ dx: Double, _ dy: Double) {
        guard sess != nil else { return }
        let a = CGPoint(x: 0.5 - dx * 0.3, y: 0.5 - dy * 0.3), b = CGPoint(x: 0.5 + dx * 0.3, y: 0.5 + dy * 0.3)
        Task { [weak self] in
            let t0 = ProcessInfo.processInfo.systemUptime, n = 9
            self?.tap(.down, id: 1, a, at: t0)
            for i in 1...n {
                try? await Task.sleep(for: .milliseconds(8))
                let k = Double(i) / Double(n), e = k * (2 - k)
                self?.tap(.move, id: 1, CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e), at: t0 + 0.008 * Double(i))
            }
            self?.tap(.up, id: 1, b, at: t0 + 0.008 * Double(n + 1))
        }
    }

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
