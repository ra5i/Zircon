import AppKit
import AVFoundation
import SwiftUI

/// The live phone screen. Displays decoded video and turns pointer and keyboard input into touches and keys.
final class PhoneScreenNSView: NSView {
    let display = AVSampleBufferDisplayLayer()
    weak var model: RCModel?
    private var videoSize = CGSize(width: 1284, height: 2778)
    private var scrollStart: CGPoint?
    private var scrollPoint = CGPoint.zero
    private var wheelTimer: Timer?
    private var pointerDown = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        display.videoGravity = .resizeAspect
        display.frame = bounds
        display.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(display)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("iPhone screen")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setVideoSize(_ s: CGSize) { videoSize = s }

    /// The rectangle the video occupies inside the view (aspect fit, centered).
    var contentRect: CGRect {
        let b = bounds
        guard videoSize.width > 0, videoSize.height > 0, b.width > 0, b.height > 0 else { return .zero }
        let scale = min(b.width / videoSize.width, b.height / videoSize.height)
        let w = videoSize.width * scale, h = videoSize.height * scale
        return CGRect(x: b.midX - w / 2, y: b.midY - h / 2, width: w, height: h)
    }

    /// View point to normalized phone coordinates (0...1, origin top left), or nil outside the image.
    func normalized(_ p: CGPoint, clamp: Bool = false) -> CGPoint? {
        let r = contentRect
        guard r.width > 0 else { return nil }
        var x = (p.x - r.minX) / r.width, y = (r.maxY - p.y) / r.height
        if clamp { x = min(max(x, 0), 1); y = min(max(y, 0), 1) }
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return CGPoint(x: x, y: y)
    }

    private func local(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        guard let p = normalized(local(e)) else { return }
        pointerDown = true
        model?.touch(.down, finger: 0, p, time: e.timestamp)
    }

    override func mouseDragged(with e: NSEvent) {
        guard pointerDown, let p = normalized(local(e), clamp: true) else { return }
        model?.touch(.move, finger: 0, p, time: e.timestamp)
    }

    override func mouseUp(with e: NSEvent) {
        guard pointerDown else { return }
        pointerDown = false
        model?.touch(.up, finger: 0, normalized(local(e), clamp: true) ?? .zero, time: e.timestamp)
    }

    /// Trackpad scrolling becomes a one-finger drag (finger 1), so iOS applies its own momentum
    /// when the finger lifts. Mouse wheels without phases become short drags per burst.
    override func scrollWheel(with e: NSEvent) {
        if !e.momentumPhase.isEmpty { return }
        let r = contentRect
        guard r.width > 0 else { return }
        let dx = e.scrollingDeltaX * (e.hasPreciseScrollingDeltas ? 1 : 12) / r.width
        let dy = e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 12) / r.height
        if e.phase.contains(.began) || (e.phase.isEmpty && scrollStart == nil) {
            guard let p = normalized(local(e)) else { return }
            scrollStart = p; scrollPoint = p
            model?.touch(.down, finger: 1, p, time: e.timestamp)
        }
        guard scrollStart != nil else { return }
        scrollPoint.x = min(max(scrollPoint.x + dx, 0), 1)
        scrollPoint.y = min(max(scrollPoint.y + dy, 0), 1)   // content follows the fingers, as on the phone
        model?.touch(.move, finger: 1, scrollPoint, time: e.timestamp)
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
            endScroll()
        } else if e.phase.isEmpty {
            wheelTimer?.invalidate()
            wheelTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in self?.endScroll() }
        }
    }

    private func endScroll() {
        wheelTimer?.invalidate()
        guard scrollStart != nil else { return }
        scrollStart = nil
        model?.touch(.up, finger: 1, scrollPoint)
    }

    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) { super.keyDown(with: e); return }
        guard !e.isARepeat, let u = KeyMap.usage(e.keyCode) else { return }
        model?.key(usage: u, down: true)
    }

    override func keyUp(with e: NSEvent) {
        guard let u = KeyMap.usage(e.keyCode) else { return }
        model?.key(usage: u, down: false)
    }

    override func flagsChanged(with e: NSEvent) {
        guard let u = KeyMap.usage(e.keyCode), let flag = KeyMap.flag(e.keyCode) else { return }
        model?.key(usage: u, down: e.modifierFlags.contains(flag))
    }

    override func resignFirstResponder() -> Bool {
        model?.releaseAll()
        pointerDown = false
        scrollStart = nil
        return true
    }
}

struct PhoneScreen: NSViewRepresentable {
    let model: RCModel
    func makeNSView(context: Context) -> PhoneScreenNSView {
        let v = PhoneScreenNSView()
        v.model = model
        model.screen = v
        return v
    }
    func updateNSView(_ v: PhoneScreenNSView, context: Context) {}
}

/// Mac virtual key codes to USB HID keyboard usages (page 7). Positional: the phone applies its own layout.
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
    static func usage(_ code: UInt16) -> UInt16? { table[code] }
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
