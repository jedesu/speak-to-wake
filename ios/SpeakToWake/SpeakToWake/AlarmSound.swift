import AVFoundation
import AudioToolbox

/// Keeps an alarm sound going inside the challenge until it's passed, the way
/// Alarmy does. (Tapping Speak silences the system alarm, so without this the
/// challenge screen would be quiet.)
///
/// The sound pauses while the mic listens (so the recognizer doesn't hear it) and
/// while a word is read aloud, then comes back.
final class AlarmSound {
    static let shared = AlarmSound()

    private var player: AVAudioPlayer?
    private var isOn = false
    private var pauseReasons: Set<String> = []
    private var holdTask: Task<Void, Never>?
    private var vibrateTask: Task<Void, Never>?
    private var startedAt = Date.now
    private var playingSound: AlarmSoundOption?
    private var previewPlayer: AVAudioPlayer?
    private var previewTask: Task<Void, Never>?

    /// With gentle wake-up on, the sound grows from quiet to full over this long.
    static let rampSeconds: TimeInterval = 30
    /// Volume in demo mode (0 to 1, on top of the phone's volume).
    static let demoVolume: Float = 0.12

    func start() {
        stopPreview()
        if !isOn { startedAt = .now }
        isOn = true
        update()
    }

    func stop() {
        isOn = false
        pauseReasons.removeAll()
        holdTask?.cancel()
        update()
    }

    /// Pause for a reason ("listening", "speaking"); plays again once no reasons are left.
    func setPaused(_ paused: Bool, reason: String) {
        if paused {
            pauseReasons.insert(reason)
        } else {
            pauseReasons.remove(reason)
        }
        update()
    }

    /// Quiet for a few seconds, e.g. while the app reads a word aloud.
    func hold(for seconds: Double) {
        guard isOn else { return }
        setPaused(true, reason: "speaking")
        holdTask?.cancel()
        holdTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            setPaused(false, reason: "speaking")
        }
    }

    private func update() {
        guard isOn && pauseReasons.isEmpty && !LiveTranscriber.isRecording else {
            player?.pause()
            vibrateTask?.cancel()
            vibrateTask = nil
            return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            print("[AlarmSound] session error: \(error)")
        }
        if player == nil || playingSound != AlarmSoundOption.current {
            player?.stop()
            player = nil
            playingSound = AlarmSoundOption.current
            do {
                guard let url = AlarmSoundOption.current.url else { throw CocoaError(.fileNoSuchFile) }
                player = try AVAudioPlayer(contentsOf: url)
                player?.numberOfLoops = -1  // forever, until stopped
            } catch {
                print("[AlarmSound] player error: \(error)")
            }
        }
        if AppSettings.demoMode {
            // On stage: audible, but not painful.
            player?.volume = Self.demoVolume
        } else if AppSettings.gentleWakeUp {
            let elapsed = Date.now.timeIntervalSince(startedAt)
            let progress = min(1, elapsed / Self.rampSeconds)
            player?.volume = Float(0.15 + 0.85 * progress)
            player?.setVolume(1, fadeDuration: max(0, Self.rampSeconds - elapsed))
        } else {
            player?.volume = 1
        }
        player?.play()
        startVibrating()
    }

    /// A buzz with every round of beeps, in case the phone is under a pillow.
    private func startVibrating() {
        guard vibrateTask == nil else { return }
        vibrateTask = Task {
            while !Task.isCancelled {
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                try? await Task.sleep(for: .seconds(Self.patternSeconds))
            }
        }
    }

    /// How often the phone buzzes while the sound plays.
    private static let patternSeconds = 1.2

    /// Plays a few seconds of a sound, for the sound picker. Not while an alarm rings.
    func preview(_ option: AlarmSoundOption) {
        guard !isOn, let url = option.url else { return }
        previewTask?.cancel()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        previewPlayer = try? AVAudioPlayer(contentsOf: url)
        previewPlayer?.volume = AppSettings.demoMode ? Self.demoVolume : 1
        previewPlayer?.play()
        previewTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            stopPreview()
        }
    }

    func stopPreview() {
        previewTask?.cancel()
        previewPlayer?.setVolume(0, fadeDuration: 0.3)
        let player = previewPlayer
        Task {
            try? await Task.sleep(for: .seconds(0.35))
            player?.stop()
        }
        previewPlayer = nil
    }
}

/// The alarm sounds a user can pick (Settings > Sound, the alarm screen, onboarding).
/// The same file plays for AlarmKit's first ring and in the challenge, so the sound
/// doesn't change when Speak is tapped. Files must stay under 30 seconds, the AlarmKit
/// limit. All but Classic beeps are CC0 (public domain) recordings from Freesound,
/// trimmed or looped to fit; sources are in data/source/alarm-sounds.md.
enum AlarmSoundOption: String, CaseIterable, Identifiable {
    case marimba, beeps, bells, digital, musicBox, harp, birds, rooster, ocean, ukulele

    var id: String { rawValue }

    private var info: (name: String, detail: String, icon: String, file: String) {
        switch self {
        case .beeps: ("Classic beeps", "Sharp and loud", "waveform", "MingoAlarm")
        case .bells: ("Twin bells", "Old-school wind-up alarm clock", "alarm", "AlarmBells")
        case .digital: ("Digital clock", "Bedside clock beeping", "clock", "AlarmDigital")
        case .musicBox: ("Music box", "Soft and gentle", "gift", "AlarmMusicBox")
        case .harp: ("Harp", "Gentle strums", "music.note", "AlarmHarp")
        case .marimba: ("Marimba", "Happy, bouncy tune (default)", "music.quarternote.3", "AlarmMarimba")
        case .birds: ("Morning birds", "Birdsong at dawn", "bird", "AlarmBirds")
        case .rooster: ("Rooster", "Cock-a-doodle-doo", "sunrise", "AlarmRooster")
        case .ocean: ("Ocean waves", "Calm waves on a beach", "water.waves", "AlarmOcean")
        case .ukulele: ("Ukulele", "Cheerful little tune", "guitars", "AlarmUkulele")
        }
    }

    var name: String { info.name }
    var detail: String { info.detail }
    var icon: String { info.icon }
    /// File name in the app bundle, as AlarmKit's `.named(...)` wants it.
    var fileName: String { info.file + ".wav" }
    var url: URL? { Bundle.main.url(forResource: info.file, withExtension: "wav") }

    /// The sound for someone who hasn't picked one (user decision, Dec 2026: not the beeps).
    static let standard = AlarmSoundOption.marimba

    /// The sound picked in Settings.
    static var current: AlarmSoundOption {
        AlarmSoundOption(rawValue: UserDefaults.standard.string(forKey: AppSettings.Key.alarmSound) ?? "") ?? standard
    }
}
