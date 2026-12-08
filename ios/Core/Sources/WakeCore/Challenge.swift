import Foundation

/// One wake-up prompt type: speaking, or one of the tap quizzes.
public enum Challenge: Hashable, Sendable {
    /// See the word, say it.
    case sayIt
    /// Hear the word, say it back.
    case hearAndRepeat
    /// Read the example sentence aloud.
    case readAloud
    /// A tap quiz. Match pairs only when the Matching format is on (it shows four words).
    case tap(Quiz.Kind)

    public var isSpeech: Bool {
        if case .tap = self { false } else { true }
    }

    /// The name saved in the attempt log.
    public var logName: String {
        switch self {
        case .sayIt: "say_it"
        case .hearAndRepeat: "hear_and_repeat"
        case .readAloud: "read_aloud"
        case .tap(let kind): kind.rawValue
        }
    }
}

/// The quiz formats a Pro user can turn on or off for the alarm (Settings > Quiz formats).
public enum QuizFormat: String, CaseIterable, Sendable {
    /// Say it, hear and repeat, read aloud.
    case speaking
    /// Pick one answer: meaning, English to word, hear and tap, true or false, fill the blank.
    case multipleChoice
    /// Picture match and match pairs.
    case matching

    public var tapKinds: Set<Quiz.Kind> {
        switch self {
        case .speaking: []
        case .multipleChoice: [.meaningToEnglish, .meaningToChinese, .hearAndTap, .trueFalse, .fillBlank]
        case .matching: [.pictureMatch, .matchPairs]
        }
    }
}

/// Decides which challenge each wake-up word gets.
///
/// Rules (PLAN.md and CLAUDE.md):
/// * At least one speech prompt per wake-up, when any word allows it.
/// * Speech only for words of 2+ characters: the recognizer often mishears a
///   lone syllable (水 shuì came out as 对 duì). Single-character words can still
///   be read aloud through their example sentence.
/// * After `speechFallbackAfter` failed speech tries in a row, switch to a tap quiz.
public struct ChallengePlanner: Sendable {
    public let maker: QuizMaker
    /// Tap quiz kinds allowed by the user's formats.
    public let tapKinds: Set<Quiz.Kind>
    public static let minSpeechCharacters = 2
    public static let speechFallbackAfter = 2
    /// Chance that a word gets a speech prompt rather than a tap quiz.
    public static let speechShare = 0.5
    /// Languages with a speech matcher (PinyinMatcher's Matcher, KoreanMatcher, JapaneseMatcher).
    public static let speechLanguages: Set<String> = ["zh-CN", "ko-KR", "ja-JP"]

    /// `formats` limits the tap quizzes (speaking is controlled by `allowSpeech`).
    /// Without multiple choice or matching on, words fall back to multiple choice
    /// when they can't be spoken.
    public init(maker: QuizMaker, formats: Set<QuizFormat> = Set(QuizFormat.allCases)) {
        self.maker = maker
        self.tapKinds = formats.reduce(into: Set<Quiz.Kind>()) { $0.formUnion($1.tapKinds) }
    }

    public func speechChallenges(for word: Word) -> [Challenge] {
        guard Self.speechLanguages.contains(word.language) else { return [] }
        var challenges: [Challenge] = []
        if spokenLength(word.reading ?? word.text) >= Self.minSpeechCharacters {
            challenges += [.sayIt, .hearAndRepeat]
        }
        if let example = word.example, spokenLength(example.reading ?? example.text) >= Self.minSpeechCharacters {
            challenges.append(.readAloud)
        }
        return challenges
    }

    /// Never empty: if none of the allowed kinds fit this word, any multiple choice kind.
    public func tapChallenges(for word: Word) -> [Challenge] {
        let available = maker.availableKinds(for: word)
        let allowed = available.filter(tapKinds.contains)
        let fallback = available.filter(QuizFormat.multipleChoice.tapKinds.contains)
        return (allowed.isEmpty ? fallback : allowed).map(Challenge.tap)
    }

    /// One challenge per word, with at least one speech prompt if possible.
    /// `allowSpeech` false (the user turned speaking off) gives tap quizzes only.
    public func plan<R: RandomNumberGenerator>(_ words: [Word], requireSpeech: Bool = true, allowSpeech: Bool = true,
                                               using rng: inout R) -> [Challenge] {
        var plan = words.map { word -> Challenge in
            let speech = allowSpeech ? speechChallenges(for: word) : []
            // Speaking only (no tap formats on): speak whenever the word allows it.
            let share = tapKinds.isEmpty ? 1 : Self.speechShare
            if !speech.isEmpty && Double.random(in: 0..<1, using: &rng) < share {
                return speech.randomElement(using: &rng)!
            }
            return tapChallenges(for: word).randomElement(using: &rng)!
        }
        if allowSpeech && requireSpeech && !plan.contains(where: \.isSpeech),
           let i = words.firstIndex(where: { !speechChallenges(for: $0).isEmpty }) {
            plan[i] = speechChallenges(for: words[i]).randomElement(using: &rng)!
        }
        return plan
    }

    /// The challenge for a replacement word after a wrong answer. Speech stays
    /// speech (so the wake-up keeps its speaking prompt) until too many misses in a row.
    public func replacement<R: RandomNumberGenerator>(after missed: Challenge, for word: Word,
                                                      speechMissesInARow: Int, allowSpeech: Bool = true,
                                                      using rng: inout R) -> Challenge {
        if allowSpeech && missed.isSpeech && speechMissesInARow < Self.speechFallbackAfter,
           let speech = speechChallenges(for: word).randomElement(using: &rng) {
            return speech
        }
        return tapChallenges(for: word).randomElement(using: &rng)!
    }

    /// Spoken units: Chinese characters, Hangul syllables or kana. Japanese passes its
    /// reading, so 猫 counts as ねこ (2); one-syllable words like 水 and 물 get tap quizzes.
    private func spokenLength(_ text: String) -> Int {
        text.unicodeScalars.count {
            (0x4E00...0x9FFF).contains($0.value) || (0xAC00...0xD7A3).contains($0.value)
                || (0x3041...0x3096).contains($0.value) || (0x30A1...0x30FA).contains($0.value)
        }
    }
}
