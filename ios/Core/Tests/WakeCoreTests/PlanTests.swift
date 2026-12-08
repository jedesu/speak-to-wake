import Foundation
import Testing
@testable import WakeCore

private let today = Day(year: 2026, month: 12, day: 1)

private func days(_ offsets: ClosedRange<Int>) -> Set<Day> {
    Set(offsets.map { today - $0 })
}

@Test func levelOneIsFreeAndHigherLevelsNeedProOrAToken() {
    let free = library.hskLevels[0].packs[0]
    let pro = library.hskLevels[1].packs[0]
    #expect(FreePlan.canOpen(free, isPro: false, unlockedPackIDs: []))
    #expect(!FreePlan.canOpen(pro, isPro: false, unlockedPackIDs: []))
    #expect(FreePlan.canOpen(pro, isPro: true, unlockedPackIDs: []))
    #expect(FreePlan.canOpen(pro, isPro: false, unlockedPackIDs: [pro.id]))
}

@Test func sevenWakeUpsInARowEarnOneToken() {
    #expect(FreePlan.tokensEarned(wakeDays: days(0...5)) == 0)
    #expect(FreePlan.tokensEarned(wakeDays: days(0...6)) == 1)
    #expect(FreePlan.tokensEarned(wakeDays: days(0...14)) == 2)
}

@Test func aMissedDayStartsOver() {
    // 4 days, a gap, then 4 more: no token yet.
    var wake = days(0...3)
    wake.formUnion(days(5...8))
    #expect(FreePlan.tokensEarned(wakeDays: wake) == 0)
    #expect(FreePlan.currentStreak(wakeDays: wake, today: today) == 4)
}

@Test func spentTokensAreSubtracted() {
    #expect(FreePlan.tokensLeft(wakeDays: days(0...13), unlockedPackIDs: ["a"]) == 1)
    #expect(FreePlan.tokensLeft(wakeDays: days(0...6), unlockedPackIDs: ["a", "b"]) == 0)
}

@Test func streakCountsFromYesterdayUntilTodaysAlarmIsDone() {
    #expect(FreePlan.currentStreak(wakeDays: days(1...3), today: today) == 3)
    #expect(FreePlan.currentStreak(wakeDays: days(0...3), today: today) == 4)
    #expect(FreePlan.currentStreak(wakeDays: days(2...3), today: today) == 0)
    #expect(FreePlan.daysToNextToken(wakeDays: days(1...3), today: today) == 4)
    #expect(FreePlan.daysToNextToken(wakeDays: days(0...6), today: today) == 7)
}

@Test func weightedPickHasNoRepeatsAndOnlyLearnedWords() {
    let cards = library.words.prefix(10).map { SRS.learn($0.id, today: today) }
    var rng = SeededRandom(seed: 1)
    let picked = FreePlan.pickWeighted(cards, n: 3, today: today, using: &rng)
    #expect(picked.count == 3 && Set(picked).count == 3)
    #expect(Set(picked).isSubset(of: Set(cards.map(\.itemID))))
    #expect(FreePlan.pickWeighted(cards, n: 50, today: today, using: &rng).count == 10)
}

@Test func missedWordsComeUpMoreThanWordsYouKnow() {
    var missed = SRS.learn("missed", today: today - 5)
    missed = SRS.review(missed, .missed, today: today - 3)
    missed = SRS.review(missed, .missed, today: today - 2)
    var known = SRS.learn("known", today: today - 30)
    for day in [29, 27, 23, 15] { known = SRS.review(known, .correct, today: today - day) }
    let fresh = SRS.learn("fresh", today: today - 1)
    #expect(FreePlan.weight(missed, today: today) == 5)
    #expect(FreePlan.weight(known, today: today) == 0.2)
    #expect(FreePlan.weight(fresh, today: today) == 1)

    var rng = SeededRandom(seed: 7)
    var counts: [String: Int] = [:]
    for _ in 0..<3000 {
        counts[FreePlan.pickWeighted([missed, known, fresh], n: 1, today: today, using: &rng)[0], default: 0] += 1
    }
    // About 5 : 1 : 0.2 out of 6.2, so roughly 2400 / 480 / 100.
    #expect(counts["missed", default: 0] > 2100)
    #expect(counts["fresh", default: 0] > counts["known", default: 0] * 2)
    #expect(counts["known", default: 0] > 0)  // known words still come back now and then
}

@Test func aWordRightYesterdayIsRarelyAskedToday() {
    var word = SRS.learn("w", today: today - 3)
    word = SRS.review(word, .correct, today: today - 1)  // right yesterday: due in 2 days
    #expect(FreePlan.weight(word, today: today) == 0.5 * 0.25)
    var missed = SRS.learn("m", today: today - 3)
    missed = SRS.review(missed, .missed, today: today - 1)  // wrong yesterday: no discount
    #expect(FreePlan.weight(missed, today: today) == 3)
}
