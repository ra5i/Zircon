import AppKit
import AVFoundation
import SwiftUI

final class ScreenView: NSView {
    let vid = AVSampleBufferDisplayLayer()
    weak var model: Model?
    private var vsize = CGSize(width: 1284, height: 2778)
    private var from: CGPoint?
    private var at = CGPoint.zero
    private var clock: Timer?
    private var held = false
    private var base = CGPoint.zero
    private var hist = [(t: TimeInterval, p: CGPoint)]()
    private var tail: (id: UInt8, p: CGPoint)?
    private var o0 = CGPoint.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        vid.videoGravity = .resizeAspect
        vid.frame = bounds
        vid.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(vid)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("iPhone screen")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func fit(_ s: CGSize) { vsize = s }

    var area: CGRect {
        let b = bounds
        guard vsize.width > 0, vsize.height > 0, b.width > 0, b.height > 0 else { return .zero }
        let k = min(b.width / vsize.width, b.height / vsize.height)
        let w = vsize.width * k, h = vsize.height * k
        return CGRect(x: b.midX - w / 2, y: b.midY - h / 2, width: w, height: h)
    }

    func norm(_ p: CGPoint, clamp: Bool = false) -> CGPoint? {
        let r = area
        guard r.width > 0 else { return nil }
        var x = (p.x - r.minX) / r.width, y = (r.maxY - p.y) / r.height
        if clamp {
            x = min(max(x, 0), 1)
            y = min(max(y, 0), 1)
        }
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return CGPoint(x: x, y: y)
    }

    private func loc(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        flush()
        guard let p = norm(loc(e)) else { return }
        held = true
        hist = [(e.timestamp, p)]
        o0 = p
        model?.tap(.down, id: 0, p, at: e.timestamp)
    }

    override func mouseDragged(with e: NSEvent) {
        guard held, let p = norm(loc(e), clamp: true) else { return }
        note(p, e.timestamp)
        model?.tap(.move, id: 0, p, at: e.timestamp)
    }

    override func mouseUp(with e: NSEvent) {
        guard held else { return }
        held = false
        fling(0, norm(loc(e), clamp: true) ?? hist.last?.p ?? .zero, e.timestamp, gain: 1.25, least: 0.7)
    }

    override func scrollWheel(with e: NSEvent) {
        if !e.momentumPhase.isEmpty { return }
        let r = area
        guard r.width > 0 else { return }
        if e.phase.contains(.ended) {
            release(e.timestamp)
            return
        }
        if e.phase.contains(.cancelled) {
            lift()
            return
        }
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1.4 : 14
        let dx = e.scrollingDeltaX * k / r.width
        let dy = e.scrollingDeltaY * k / r.height
        if from == nil {
            guard e.phase.isEmpty || e.phase.contains(.began) || e.phase.contains(.changed), dx != 0 || dy != 0 else { return }
            guard let q = norm(loc(e)) else { return }
            flush()
            let p = CGPoint(x: min(max(q.x, 0.12), 0.88), y: min(max(q.y, 0.12), 0.88))
            from = p
            base = p
            at = p
            hist = [(e.timestamp, p)]
            model?.tap(.down, id: 1, p, at: e.timestamp)
        }
        let nx = at.x + dx, ny = at.y + dy
        if nx < 0.03 || nx > 0.97 || ny < 0.03 || ny > 0.97 {
            model?.tap(.up, id: 1, at, at: e.timestamp)
            at = base
            hist = [(e.timestamp, base)]
            model?.tap(.down, id: 1, at, at: e.timestamp)
        }
        at = CGPoint(x: min(max(at.x + dx, 0.03), 0.97), y: min(max(at.y + dy, 0.03), 0.97))
        note(at, e.timestamp)
        model?.tap(.move, id: 1, at, at: e.timestamp)
        if e.phase.isEmpty {
            clock?.invalidate()
            clock = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: false) { [weak self] _ in self?.lift() }
        }
    }

    private func note(_ p: CGPoint, _ t: TimeInterval) {
        hist.append((t, p))
        hist.removeAll { t - $0.t > 0.08 }
    }

    static func speed(_ h: [(t: TimeInterval, p: CGPoint)], now: TimeInterval) -> CGVector {
        guard let a = h.first, let b = h.last, b.t - a.t > 0.004, now - b.t < 0.06 else { return .zero }
        return CGVector(dx: (b.p.x - a.p.x) / (b.t - a.t), dy: (b.p.y - a.p.y) / (b.t - a.t))
    }

    private func release(_ t: TimeInterval) {
        clock?.invalidate()
        guard from != nil else { return }
        from = nil
        fling(1, at, t, gain: 1.5, least: 0.15)
    }

    private func fling(_ id: UInt8, _ p: CGPoint, _ t: TimeInterval, gain: CGFloat, least: CGFloat) {
        var v = Self.speed(hist, now: t)
        hist = []
        if id == 0 {
            let dx = p.x - o0.x, dy = p.y - o0.y, d = hypot(dx, dy), sp = hypot(v.dx, v.dy)
            if d > 0.12, sp > 0.25, sp < 1.4, (v.dx * dx + v.dy * dy) / (sp * d) > 0.5 { v = CGVector(dx: dx / d * 1.4, dy: dy / d * 1.4) }
        }
        guard hypot(v.dx, v.dy) > least else {
            model?.tap(.up, id: id, p, at: t)
            return
        }
        let step = 0.008, n = 3
        tail = (id, p)
        for i in 1...n {
            DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(i)) { [weak self] in
                guard let self, let q = self.tail, q.id == id else { return }
                let w = CGPoint(x: min(max(q.p.x + v.dx * gain * step, 0), 1), y: min(max(q.p.y + v.dy * gain * step, 0), 1))
                self.tail = (id, w)
                self.model?.tap(.move, id: id, w)
                if i == n { self.flush() }
            }
        }
    }

    private func flush() {
        guard let q = tail else { return }
        tail = nil
        model?.tap(.up, id: q.id, q.p)
    }

    private func lift() {
        clock?.invalidate()
        guard from != nil else { return }
        from = nil
        model?.tap(.up, id: 1, at)
    }

    private var navd = Set<UInt16>()

    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) { super.keyDown(with: e); return }
        guard let m = model, let u = KeyMap.use(e.keyCode) else { return }
        let bare = e.modifierFlags.intersection([.control, .option, .command, .shift]).isEmpty
        if bare, !m.typing, UserDefaults.standard.object(forKey: "wasd") as? Bool ?? true, let go = Self.nav[e.keyCode] {
            navd.insert(e.keyCode)
            if !e.isARepeat { go(m) }
            return
        }
        if e.keyCode == 53 { m.plain() } else if u >= 0x04, u <= 0x38, !Self.nav.keys.contains(e.keyCode) || m.typing { m.typed() }
        guard !e.isARepeat else { return }
        m.key(use: u, down: true)
    }

    static let nav: [UInt16: (Model) -> Void] = [
        13: { $0.apps() }, 1: { $0.home() }, 0: { $0.swipe(UserDefaults.standard.bool(forKey: "flipad") ? -1 : 1, 0) }, 2: { $0.swipe(UserDefaults.standard.bool(forKey: "flipad") ? 1 : -1, 0) },
    ]

    override func keyUp(with e: NSEvent) {
        if navd.remove(e.keyCode) != nil { return }
        guard let u = KeyMap.use(e.keyCode) else { return }
        model?.key(use: u, down: false)
    }

    override func flagsChanged(with e: NSEvent) {
        guard let u = KeyMap.use(e.keyCode), let f = KeyMap.flag(e.keyCode) else { return }
        model?.key(use: u, down: e.modifierFlags.contains(f))
    }

    override func resignFirstResponder() -> Bool {
        model?.relall()
        held = false
        from = nil
        tail = nil
        return true
    }
}

struct Phone: NSViewRepresentable {
    let model: Model

    func makeNSView(context: Context) -> ScreenView {
        let v = ScreenView()
        v.model = model
        model.screen = v
        return v
    }

    func updateNSView(_ v: ScreenView, context: Context) {}
}

enum KeyMap {
    private static let table: [UInt16: UInt16] = [
        0: 0x04, 11: 0x05, 8: 0x06, 2: 0x07, 14: 0x08, 3: 0x09, 5: 0x0A, 4: 0x0B, 34: 0x0C, 38: 0x0D, 40: 0x0E, 37: 0x0F,
        46: 0x10, 45: 0x11, 31: 0x12, 35: 0x13, 12: 0x14, 15: 0x15, 1: 0x16, 17: 0x17, 32: 0x18, 9: 0x19, 13: 0x1A, 7: 0x1B,
        16: 0x1C, 6: 0x1D, 18: 0x1E, 19: 0x1F, 20: 0x20, 21: 0x21, 23: 0x22, 22: 0x23, 26: 0x24, 28: 0x25, 25: 0x26, 29: 0x27,
        36: 0x28, 53: 0x29, 51: 0x2A, 48: 0x2B, 49: 0x2C, 27: 0x2D, 24: 0x2E, 33: 0x2F, 30: 0x30, 42: 0x31, 41: 0x33, 39: 0x34,
        50: 0x35, 43: 0x36, 47: 0x37, 44: 0x38, 57: 0x39, 117: 0x4C, 124: 0x4F, 123: 0x50, 125: 0x51, 126: 0x52,
        115: 0x4A, 119: 0x4D, 116: 0x4B, 121: 0x4E, 10: 0x64,
        59: 0xE0, 56: 0xE1, 58: 0xE2, 55: 0xE3, 62: 0xE4, 60: 0xE5, 61: 0xE6, 54: 0xE7,
    ]

    static func use(_ code: UInt16) -> UInt16? { table[code] }

    static func flag(_ code: UInt16) -> NSEvent.ModifierFlags? {
        switch code {
        case 59, 62: .control
        case 56, 60: .shift
        case 58, 61: .option
        case 55, 54: .command
        case 57: .capsLock
        default: nil
        }
    }
}
