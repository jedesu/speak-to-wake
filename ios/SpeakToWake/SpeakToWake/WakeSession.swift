import Foundation
import SwiftData
import WakeCore

/// One wake-up: `required` correct answers turn the alarm off.
///
/// Words come from the review schedule (learned words only, most overdue first).
/// A wrong answer swaps in a different word that must be answered instead.
@Observable
final class WakeSession {
    struct Prompt: Identifiable {
        let id = UUID()
        let word: Word
        let challenge: Challenge
        /// Built ahead of time for tap challenges, so it doesn't change on redraw.
        let quiz: Quiz?
    }

    let required: Int
    let startedAt = Date.now
    private(set) var prompt: Prompt?
    private(set) var passed = 0
    private(set) var message: String?
    private(set) var finished = false

    var hasWords: Bool { !pool.isEmpty }

    private let planner = ChallengePlanner(maker: QuizMaker(library: AppContent.library), formats: AppSettings.quizFormats)
    private var pool: [Word] = []
    private var planned: [(word: Word, challenge: Challenge)] = []
    private var nextIndex = 0
    private var answeredOnce: Set<String> = []
    private var speechMissesInARow = 0
    private var misses = 0
    private var rng = SystemRandomNumberGenerator()

    private let allowSpeech: Bool

    init(reviews: [ReviewState], required: Int = AppSettings.promptsPerWake, allowSpeech: Bool = AppSettings.speakingOn,
         difficulty: SRS.Difficulty = .normal) {
        self.allowSpeech = allowSpeech
        // The alarm asks words in the language picked now; other languages' progress waits.
        let library = AppContent.library
        let reviews = reviews.forLanguage(library.language)
        let pool = reviews.compactMap { library.word(id: $0.wordID) }
        self.required = min(required, max(pool.count, 1))
        self.pool = pool
        // Pro: the words you're about to forget. Free: weak words more often (FreePlan.pickWeighted).
        let ids = AppSettings.isPro
            ? SRS.pickForAlarm(reviews.map(\.card), today: .today, n: self.required, difficulty: difficulty)
            : FreePlan.pickWeighted(reviews.map(\.card), n: self.required, today: .today, using: &rng)
        let words = ids.compactMap { library.word(id: $0) }
        planned = Array(zip(words, planner.plan(words, allowSpeech: allowSpeech, using: &rng)))
        advance()
    }

    /// Call when a prompt is answered. Updates the review schedule and the log.
    func answer(correct: Bool, transcript: String? = nil, score: Double? = nil, chosen: String? = nil,
                usedHint: Bool = false, reviews: [ReviewState], context: ModelContext) {
        guard let prompt else { return }
        context.insert(Attempt(wordID: prompt.word.id, challengeType: prompt.challenge.logName, context: "wake",
                               passed: correct, retryNumber: misses, transcript: transcript, matchScore: score,
                               chosenOption: chosen))
        // Only the first answer for a word moves it in the review schedule.
        if answeredOnce.insert(prompt.word.id).inserted,
           let state = reviews.first(where: { $0.wordID == prompt.word.id }) {
            // A hint still counts as right, but the word stays in its box.
            let outcome: SRS.Outcome = !correct ? .missed : usedHint ? .correctAfterRetry : .correct
            state.update(from: SRS.review(state.card, outcome, today: .today))
        }
        try? context.save()

        if correct {
            passed += 1
            speechMissesInARow = 0
            message = nil
            if passed >= required {
                finished = true
                self.prompt = nil
            } else {
                advance()
            }
        } else {
            misses += 1
            if prompt.challenge.isSpeech { speechMissesInARow += 1 }
            replace(after: prompt)
            message = "Not quite. Try this one instead."
        }
    }

    /// "Can't speak right now": same word, as a tap question. Not counted as a miss.
    func switchToTap() {
        guard let prompt, let challenge = planner.tapChallenges(for: prompt.word).randomElement(using: &rng) else { return }
        self.prompt = make(prompt.word, challenge)
        message = nil
    }

    // MARK: Private

    private func advance() {
        if nextIndex < planned.count {
            let (word, challenge) = planned[nextIndex]
            nextIndex += 1
            prompt = make(word, challenge)
        } else if let word = pool.randomElement(using: &rng) {
            // Fewer planned words than required (a small pool): ask any learned word.
            prompt = make(word, planner.plan([word], allowSpeech: allowSpeech, using: &rng)[0])
        }
    }

    private func replace(after missed: Prompt) {
        let others = pool.filter { $0 != missed.word }
        let word = others.randomElement(using: &rng) ?? missed.word
        let challenge = planner.replacement(after: missed.challenge, for: word, speechMissesInARow: speechMissesInARow,
                                            allowSpeech: allowSpeech, using: &rng)
        prompt = make(word, challenge)
    }

    private func make(_ word: Word, _ challenge: Challenge) -> Prompt {
        var challenge = challenge
        var quiz: Quiz?
        if case .tap(let kind) = challenge {
            let maker = Learning.quizMaker(for: word)
            // Match pairs shows four words, so it uses learned words only (the alarm never teaches).
            quiz = try? maker.make(kind, for: word, pool: kind == .matchPairs ? pool : Learning.pool(for: word))
            if quiz == nil {
                // E.g. match pairs with fewer than 4 words learned: ask a meaning question instead.
                challenge = .tap(.meaningToEnglish)
                quiz = try? maker.make(.meaningToEnglish, for: word, pool: Learning.pool(for: word))
            }
        }
        return Prompt(word: word, challenge: challenge, quiz: quiz)
    }
}
