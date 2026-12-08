import AVFoundation
import UIKit

/// The little "ding" and tap for a right answer, and a soft low "bonk" for a miss,
/// in quizzes, Review and the wake-up challenge. It plays over the alarm sound without stopping it, and follows
/// the Silent switch outside the alarm.
@MainActor
enum AnswerFeedback {
    private static let rightPlayer = makePlayer(
        sound([(1318.5, 0, 0.08), (1760.0, 0.08, 0.18)], length: 0.55), volume: 0.7)
    private static let wrongPlayer = makePlayer(
        sound([(330.0, 0, 0.10), (247.0, 0.12, 0.22)], length: 0.6), volume: 0.8)

    static func right() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        play(rightPlayer)
    }

    static func wrong() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        play(wrongPlayer)
    }

    private static func play(_ player: AVAudioPlayer?) {
        guard let player else { return }
        player.currentTime = 0
        player.play()
    }

    private static func makePlayer(_ data: Data, volume: Float) -> AVAudioPlayer? {
        let player = try? AVAudioPlayer(data: data)
        player?.volume = volume
        player?.prepareToPlay()
        return player
    }

    /// Short bell notes as a WAV in memory: (frequency, start second, decay seconds).
    /// Right: two notes going up (E6, A6), like a check mark. Wrong: two notes going
    /// down (E4, B3), low and soft so it doesn't feel like a punishment.
    private static func sound(_ notes: [(Double, Double, Double)], length: Double, sampleRate: Int = 44_100) -> Data {
        var samples = [Double](repeating: 0, count: Int(length * Double(sampleRate)))
        for (frequency, start, decay) in notes {
            let first = Int(start * Double(sampleRate))
            for i in first..<samples.count {
                let t = Double(i - first) / Double(sampleRate)
                let attack = min(1, t / 0.003)
                let tone = sin(2 * .pi * frequency * t) + 0.3 * sin(2 * .pi * frequency * 2 * t) * exp(-t / 0.05)
                samples[i] += 0.4 * attack * exp(-t / decay) * tone
            }
        }

        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let dataSize = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(36 + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16))
        append(UInt16(1)); append(UInt16(1))  // PCM, mono
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2))
        append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(dataSize)
        for sample in samples { append(Int16(max(-1, min(1, sample)) * Double(Int16.max))) }
        return data
    }
}
