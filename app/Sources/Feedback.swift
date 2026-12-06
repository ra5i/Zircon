import AVFoundation
import UIKit

/// Haptics and short sounds. The sounds are bundled WAVs and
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
        play(.ready)
    }

    /// A run failed.
    static func failure() {
        if hapticsOn { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        play(.failed)
    }

    /// Something was deleted.
    static func removed() {
        if hapticsOn { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.7) }
        play(.removed)
    }

    /// Plays a sound regardless of the setting, for the preview in Settings.
    static func preview() { play(.ready, force: true) }

    // MARK: - Sounds

    /// Bundled WAVs in Zircon.app/Sounds, made by tools/make_sounds.py.
    enum Sound: CaseIterable {
        case tick, ready, failed, removed

        /// File names; a tick picks one of four slightly different pitches so a run of steps doesn't
        /// sound like one sample on repeat.
        fileprivate var files: [String] {
            switch self {
            case .tick: return ["tick-1", "tick-2", "tick-3", "tick-4"]
            case .ready: return ["ready"]
            case .failed: return ["failed"]
            case .removed: return ["removed"]
            }
        }
    }

    // Audio is set up and played on its own queue: the first `prepareToPlay` waits on the audio
    // device and can take seconds (in the simulator it never returned), which froze the UI when
    // it ran on the main thread. Everything below the queue is touched only from it.
    private static let queue = DispatchQueue(label: "com.ra5i.zircon.sound", qos: .userInitiated)
    private static var players: [String: AVAudioPlayer] = [:]
    private static var sessionReady = false
    private static var lastTick = ""

    private static func play(_ sound: Sound, force: Bool = false) {
        guard force || soundsOn else { return }
        queue.async {
            if !sessionReady {
                try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                try? AVAudioSession.sharedInstance().setActive(true)
                sessionReady = true
            }
            var name = sound.files.randomElement()!
            if sound == .tick, name == lastTick { name = sound.files.first { $0 != lastTick }! }
            if sound == .tick { lastTick = name }
            if players[name] == nil,
               let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds"),
               let player = try? AVAudioPlayer(contentsOf: url) {
                player.prepareToPlay()
                players[name] = player
            }
            guard let player = players[name] else { return }
            player.currentTime = 0
            player.play()
        }
    }
}
