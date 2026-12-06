import AVFoundation
import UIKit

/// Haptics and short sounds. The sounds are synthesised once in memory (no audio files to ship),
/// play under the `.ambient` session so they mix with music and stay quiet when the ring switch is off,
/// and each can be turned off in Settings.
enum Feedback {
    static var soundsOn: Bool { UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true }
    static var hapticsOn: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }

    /// A button press.
    static func tap() {
        guard hapticsOn else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// One step of a run finished.
    static func step() {
        if hapticsOn { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6) }
        play(.tick)
    }

    /// The copy is ready.
    static func success() {
        if hapticsOn { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        play(.chime)
    }

    /// A run failed.
    static func failure() {
        if hapticsOn { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        play(.fail)
    }

    /// Something was deleted.
    static func removed() {
        if hapticsOn { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.7) }
        play(.drop)
    }

    /// Plays a sound regardless of the setting, for the preview in Settings.
    static func preview() { play(.chime, force: true) }

    // MARK: - Sounds

    enum Sound: CaseIterable {
        case tick, chime, fail, drop

        /// Notes as (frequency Hz, start s, length s, level).
        fileprivate var notes: [(Double, Double, Double, Double)] {
            switch self {
            case .tick: return [(1568, 0, 0.07, 0.22)]
            case .chime: return [(880, 0, 0.5, 0.25), (1318.5, 0.11, 0.6, 0.25)]
            case .fail: return [(392, 0, 0.22, 0.25), (293.7, 0.16, 0.34, 0.25)]
            case .drop: return [(659.3, 0, 0.09, 0.2), (440, 0.06, 0.14, 0.2)]
            }
        }
    }

    // Audio is set up and played on its own queue: the first `prepareToPlay` waits on the audio
    // device and can take seconds (in the simulator it never returned), which froze the UI when
    // it ran on the main thread. Everything below the queue is touched only from it.
    private static let queue = DispatchQueue(label: "com.ra5i.zircon.sound", qos: .userInitiated)
    private static var players: [Sound: AVAudioPlayer] = [:]
    private static var sessionReady = false

    private static func play(_ sound: Sound, force: Bool = false) {
        guard force || soundsOn else { return }
        queue.async {
            if !sessionReady {
                try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                try? AVAudioSession.sharedInstance().setActive(true)
                sessionReady = true
            }
            if players[sound] == nil, let player = try? AVAudioPlayer(data: wav(sound.notes)) {
                player.volume = 0.8
                player.prepareToPlay()
                players[sound] = player
            }
            guard let player = players[sound] else { return }
            player.currentTime = 0
            player.play()
        }
    }

    /// 16-bit mono WAV of soft sine notes: a quick attack, an exponential fade and a quiet octave
    /// overtone, so they sound like a small bell rather than a beep.
    private static func wav(_ notes: [(Double, Double, Double, Double)]) -> Data {
        let rate = 44_100.0
        let length = notes.map { $0.1 + $0.2 }.max() ?? 0.1
        var samples = [Double](repeating: 0, count: Int(length * rate) + 1)
        for (freq, start, dur, level) in notes {
            let first = Int(start * rate), count = Int(dur * rate)
            for i in 0..<count where first + i < samples.count {
                let t = Double(i) / rate
                let attack = min(1, t / 0.004)
                let decay = exp(-t * 5.5 / dur)
                let tone = sin(2 * .pi * freq * t) + 0.18 * sin(4 * .pi * freq * t)
                samples[first + i] += tone * attack * decay * level
            }
        }
        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for s in samples { put(Int16(max(-1, min(1, s)) * 32_000)) }
        return data
    }
}
