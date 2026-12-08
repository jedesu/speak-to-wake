import Foundation

/// Forgiving speech matcher for Korean, ported from prototype/korean.py.
///
/// Hangul is phonetic, so what the recognizer heard is compared letter by letter
/// (initial consonant, vowel, final consonant) instead of character by character.
/// Sounds most speakers merge (ㅐ/ㅔ) are nearly free; sounds learners commonly mix
/// up (ㄱ/ㅋ/ㄲ) cost half. Run the shared cases with `swift test`.
public enum KoreanMatcher {
    public static let passScore = 0.85
    public static let nearScore = 0.70
    public static let freeExtraSyllables = 2
    public static let extraPenalty = 0.10
    static let mergedCost = 0.1
    static let confusableCost = 0.5

    static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    static let vowels = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    static let finals = ["", "ㄱ", "ㄲ", "ㄳ", "ㄴ", "ㄵ", "ㄶ", "ㄷ", "ㄹ", "ㄺ", "ㄻ", "ㄼ", "ㄽ", "ㄾ",
                         "ㄿ", "ㅀ", "ㅁ", "ㅂ", "ㅄ", "ㅅ", "ㅆ", "ㅇ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]
    /// How each final sounds at the end of a syllable.
    static let finalSound: [String: String] = [
        "": "", "ㄱ": "k", "ㄲ": "k", "ㄳ": "k", "ㄴ": "n", "ㄵ": "n", "ㄶ": "n", "ㄷ": "t", "ㄹ": "l",
        "ㄺ": "k", "ㄻ": "m", "ㄼ": "l", "ㄽ": "l", "ㄾ": "l", "ㄿ": "p", "ㅀ": "l", "ㅁ": "m", "ㅂ": "p",
        "ㅄ": "p", "ㅅ": "t", "ㅆ": "t", "ㅇ": "ng", "ㅈ": "t", "ㅊ": "t", "ㅋ": "k", "ㅌ": "t", "ㅍ": "p",
        "ㅎ": "t",
    ]
    static let mergedVowels: [Set<Character>] = [["ㅐ", "ㅔ"], ["ㅙ", "ㅚ", "ㅞ"], ["ㅒ", "ㅖ"]]
    static let confusableVowels: [Set<Character>] = [["ㅓ", "ㅗ"], ["ㅡ", "ㅜ"], ["ㅕ", "ㅛ"], ["ㅢ", "ㅣ"]]
    static let confusableInitials: [Set<Character>] = [["ㄱ", "ㅋ", "ㄲ"], ["ㄷ", "ㅌ", "ㄸ"], ["ㅂ", "ㅍ", "ㅃ"],
                                                       ["ㅈ", "ㅊ", "ㅉ"], ["ㅅ", "ㅆ"], ["ㄹ", "ㄴ"]]

    static func isHangul(_ s: Unicode.Scalar) -> Bool { (0xAC00...0xD7A3).contains(s.value) }

    /// '한' -> (ㅎ, ㅏ, ㄴ).
    static func split(_ s: Unicode.Scalar) -> (Character, Character, String) {
        let code = Int(s.value) - 0xAC00
        return (initials[code / 588], vowels[(code % 588) / 28], finals[code % 28])
    }

    static let sino = ["영", "일", "이", "삼", "사", "오", "육", "칠", "팔", "구"]

    /// 12 -> 십이, 300 -> 삼백 (Sino-Korean, how recognizers' digits are read).
    static func sinoNumber(_ number: Int) -> String {
        if number == 0 { return "영" }
        var n = number, out = ""
        for (value, name) in [(1000, "천"), (100, "백"), (10, "십")] {
            let d = n / value
            n %= value
            if d > 0 { out += (d == 1 ? "" : sino[d]) + name }
        }
        return out + (n > 0 ? sino[n] : "")
    }

    /// Hangul syllables only; digits become Sino-Korean words.
    public static func normalize(_ text: String) -> [Unicode.Scalar] {
        let mapped = text.precomposedStringWithCompatibilityMapping
        var out: [Unicode.Scalar] = []
        var digits = ""
        func flush() {
            if !digits.isEmpty, digits.count < 5, let n = Int(digits) {
                out += sinoNumber(n).unicodeScalars
            }
            digits = ""
        }
        for s in mapped.unicodeScalars {
            if ("0"..."9").contains(s) { digits.unicodeScalars.append(s); continue }
            flush()
            if isHangul(s) { out.append(s) }
        }
        flush()
        return out
    }

    static func inPair(_ a: Character, _ b: Character, _ groups: [Set<Character>]) -> Bool {
        groups.contains { $0.contains(a) && $0.contains(b) }
    }

    static func syllableCost(_ t: Unicode.Scalar, _ s: Unicode.Scalar) -> Double {
        let (ti, tv, tf) = split(t), (si, sv, sf) = split(s)
        var cost = 0.0
        if ti != si { cost += inPair(ti, si, confusableInitials) ? confusableCost : 1 }
        if tv != sv {
            cost += inPair(tv, sv, mergedVowels) ? mergedCost
                : inPair(tv, sv, confusableVowels) ? confusableCost : 1
        }
        if tf != sf {
            let a = finalSound[tf] ?? "", b = finalSound[sf] ?? ""
            let nasal: Set<String> = ["n", "ng", "m"]
            cost += a == b ? 0.1 : (nasal.contains(a) && nasal.contains(b)) ? confusableCost : 1
        }
        return min(1, cost)
    }

    static func editDistance(_ t: ArraySlice<Unicode.Scalar>, _ s: ArraySlice<Unicode.Scalar>) -> Double {
        let t = Array(t), s = Array(s)
        var d = [[Double]](repeating: [Double](repeating: 0, count: s.count + 1), count: t.count + 1)
        for i in 0...t.count { d[i][0] = Double(i) }
        for j in 0...s.count { d[0][j] = Double(j) }
        if t.isEmpty || s.isEmpty { return d[t.count][s.count] }
        for i in 1...t.count {
            for j in 1...s.count {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + syllableCost(t[i - 1], s[j - 1]))
            }
        }
        return d[t.count][s.count]
    }

    static func score(_ target: [Unicode.Scalar], _ heard: [Unicode.Scalar]) -> Double {
        let n = target.count, m = heard.count
        guard n > 0, m > 0 else { return 0 }
        var best = 0.0
        for size in max(1, n - 1)...(n + 1) {
            for start in 0..<max(1, m - size + 1) {
                let window = heard[start..<min(m, start + size)]
                let penalty = extraPenalty * Double(max(0, m - window.count - freeExtraSyllables))
                best = max(best, 1 - editDistance(target[...], window) / Double(n) - penalty)
            }
        }
        return max(0, best)
    }

    public static func check(target: String, transcript: String, alternates: [String] = []) -> MatchResult {
        let heard = normalize(transcript)
        let heardText = String(String.UnicodeScalarView(heard))
        var best = MatchResult(verdict: .fail, score: 0, bestTarget: "", heardPinyin: [heardText])
        for candidate in [target] + alternates {
            let t = normalize(candidate)
            if !t.isEmpty, heardText.contains(String(String.UnicodeScalarView(t))) {
                return MatchResult(verdict: .pass, score: 1, bestTarget: candidate, heardPinyin: [heardText])
            }
            let s = score(t, heard)
            if s > best.score { best.score = s; best.bestTarget = candidate }
        }
        best.verdict = best.score >= passScore ? .pass : best.score >= nearScore ? .near : .fail
        return best
    }
}
