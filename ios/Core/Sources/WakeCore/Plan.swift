import Foundation

/// The Free vs Pro rules (PLAN.md, "Free vs Premium tiers").
///
/// * Free: level 1 sections, one language at a time, and the alarm and Review
///   pick learned words weighted by right/wrong answers (`pickWeighted`).
/// * Pro: every section, and spaced repetition (the words you're about to forget).
/// * Free users earn a **section token** for every 7 wake-ups in a row. A token
///   unlocks one Pro section for good, in every language.
public enum FreePlan {
    /// Wake-ups in a row needed to earn one token.
    public static let streakForToken = 7

    /// Whether a section can be studied.
    public static func canOpen(_ pack: Pack, isPro: Bool, unlockedPackIDs: Set<String>) -> Bool {
        pack.tier == .free || isPro || unlockedPackIDs.contains(pack.id)
    }

    /// Tokens earned so far: each run of consecutive wake-up days earns one per
    /// full 7 days (a 15-day run earns 2). Missing a day starts a new run.
    public static func tokensEarned(wakeDays: Set<Day>) -> Int {
        runs(wakeDays).reduce(0) { $0 + $1 / streakForToken }
    }

    /// Tokens not spent yet.
    public static func tokensLeft(wakeDays: Set<Day>, unlockedPackIDs: Set<String>) -> Int {
        max(0, tokensEarned(wakeDays: wakeDays) - unlockedPackIDs.count)
    }

    /// Wake-ups in a row up to today. Today not done yet doesn't break the streak
    /// (the alarm may not have rung yet), so it counts back from yesterday.
    public static func currentStreak(wakeDays: Set<Day>, today: Day) -> Int {
        var day = wakeDays.contains(today) ? today : today - 1
        var count = 0
        while wakeDays.contains(day) {
            count += 1
            day = day - 1
        }
        return count
    }

    /// Wake-ups still needed for the next token (1 to 7).
    public static func daysToNextToken(wakeDays: Set<Day>, today: Day) -> Int {
        streakForToken - currentStreak(wakeDays: wakeDays, today: today) % streakForToken
    }

    /// Free users' alarm and Review: `n` learned words, picked by how you've done
    /// with each one (no repeats). Simpler than Pro's spaced repetition, which plans
    /// *when* each word comes back; this only makes weak words more likely.
    ///
    /// Each word gets a weight (see `weight`), and a word with weight 4 is about
    /// four times as likely to be picked as a word with weight 1. Every word keeps
    /// some chance, so known words still come back now and then.
    public static func pickWeighted<R: RandomNumberGenerator>(_ cards: [Card], n: Int, today: Day,
                                                             using rng: inout R) -> [String] {
        // Weighted sampling without repeats (Efraimidis–Spirakis): give each word the
        // key u^(1/weight) for a random u in (0, 1), then keep the n largest keys.
        let keyed = cards.map { card in
            let u = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &rng)
            return (key: pow(u, 1 / weight(card, today: today)), id: card.itemID)
        }
        return keyed.sorted { $0.key > $1.key }.prefix(n).map(\.id)
    }

    /// How much a word needs practice, in plain numbers:
    ///
    ///     weight = (1 + 2 × times wrong) ÷ (1 + times right)
    ///
    /// then × 0.25 if you got it right in the last 2 days. A new word is 1; a word
    /// missed twice and right once is 2.5; a word right 4 times in a row is 0.2.
    public static func weight(_ card: Card, today: Day) -> Double {
        var weight = Double(1 + 2 * card.timesMissed) / Double(1 + card.timesCorrect)
        if gotRightRecently(card, today: today) { weight *= 0.25 }
        return weight
    }

    /// Reviewed today or yesterday, and the answer was right. A miss always makes a
    /// word due the next day, so a due date further out than that means it was right.
    static func gotRightRecently(_ card: Card, today: Day) -> Bool {
        guard let last = card.lastReviewed, today - last <= 1 else { return false }
        return card.due - last > 1
    }

    /// Lengths of the runs of consecutive days.
    static func runs(_ days: Set<Day>) -> [Int] {
        var result: [Int] = []
        var previous: Day?
        for day in days.sorted() {
            if let previous, day - previous == 1 {
                result[result.count - 1] += 1
            } else {
                result.append(1)
            }
            previous = day
        }
        return result
    }
}
