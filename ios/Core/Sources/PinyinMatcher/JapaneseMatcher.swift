import Foundation

/// Forgiving speech matcher for Japanese, ported from prototype/japanese.py.
///
/// The recognizer writes Japanese with kanji (橋), hiragana (はし) or katakana (ハシ),
/// so both the target and the transcript become hiragana, split into morae (beats:
/// か, きゃ, っ, ん, ー each count as one). Voicing slips (か/が) cost half; an extra or
/// missing small っ or long vowel costs 0.8, because it changes the word (おばさん aunt,
/// おばあさん grandma). Kanji readings come from `CFStringTokenizer`; the word data's
/// own `reading` is used for the target, which beats any automatic reading.
public enum JapaneseMatcher {
    public static let passScore = 0.85
    public static let nearScore = 0.70
    public static let freeExtraMorae = 3
    public static let extraPenalty = 0.10
    static let voicingCost = 0.5
    static let lengthCost = 0.8
    static let nCost = 0.5

    static let small: Set<Character> = Set("ゃゅょぁぃぅぇぉゎ")
    static let unvoiced: [Character: Character] = {
        let from = Array("がぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽゔ")
        let to = Array("かきくけこさしすせそたちつてとはひふへほはひふへほう")
        return Dictionary(uniqueKeysWithValues: zip(from, to))
    }()
    static let vowelOf: [Character: Character] = {
        var map: [Character: Character] = [:]
        for (vowel, row) in [("a", "あかさたなはまやらわがざだばぱぁゃゎ"), ("i", "いきしちにひみりぎじぢびぴぃ"),
                             ("u", "うくすつぬふむゆるぐずづぶぷぅゅゔ"), ("e", "えけせてねへめれげぜでべぺぇ"),
                             ("o", "おこそとのほもよろをごぞどぼぽぉょ")] {
            for ch in row { map[ch] = Character(vowel) }
        }
        return map
    }()

    // MARK: Readings

    static func isKana(_ s: Unicode.Scalar) -> Bool {
        (0x3041...0x3096).contains(s.value) || (0x30A1...0x30F6).contains(s.value) || s == "ー"
    }

    /// Katakana -> hiragana; ー stays (it means "make the vowel long").
    public static func toHiragana(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for s in text.precomposedStringWithCompatibilityMapping.unicodeScalars {
            if (0x30A1...0x30F6).contains(s.value), let h = Unicode.Scalar(s.value - 0x60) { out.append(h) } else { out.append(s) }
        }
        return String(out)
    }

    static let kanjiDigits = Array("〇一二三四五六七八九")

    /// 12 -> 十二, 300 -> 三百 (how recognizers' digits are read).
    static func kanjiNumber(_ number: Int) -> String {
        if number == 0 { return "ゼロ" }
        var n = number, out = ""
        for (value, name) in [(1000, "千"), (100, "百"), (10, "十")] {
            let d = n / value
            n %= value
            if d > 0 { out += (d == 1 ? "" : String(kanjiDigits[d])) + name }
        }
        return out + (n > 0 ? String(kanjiDigits[n]) : "")
    }

    static func replacingDigits(_ text: String) -> String {
        var out = "", digits = ""
        func flush() {
            if !digits.isEmpty, digits.count < 5, let n = Int(digits) { out += kanjiNumber(n) }
            digits = ""
        }
        for ch in text {
            if ch.isASCII, ch.isNumber { digits.append(ch); continue }
            flush()
            out.append(ch)
        }
        flush()
        return out
    }

    /// Hiragana reading of any Japanese text (kanji, kana, digits).
    public static func reading(_ text: String) -> String {
        let text = replacingDigits(text.precomposedStringWithCompatibilityMapping)
        let cf = text as CFString
        let tokenizer = CFStringTokenizerCreate(nil, cf, CFRange(location: 0, length: CFStringGetLength(cf)),
                                                kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja_JP") as CFLocale)
        var out = ""
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let token = (text as NSString).substring(with: NSRange(location: range.location, length: range.length))
            if token.unicodeScalars.allSatisfy(isKana) {
                out += toHiragana(token)  // already kana: keep it exactly, long marks included
            } else if let latin = CFStringTokenizerCopyCurrentTokenAttribute(
                tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String {
                out += latin.applyingTransform(.latinToHiragana, reverse: false) ?? ""
            }
        }
        return String(String.UnicodeScalarView(toHiragana(out).unicodeScalars.filter {
            (0x3041...0x3096).contains($0.value) || $0 == "ー"
        }))
    }

    /// 'きょうっと' -> ['きょ', 'う', 'っ', 'と'].
    static func morae(_ kana: String) -> [String] {
        var out: [String] = []
        for ch in kana {
            if small.contains(ch), !out.isEmpty { out[out.count - 1].append(ch) } else { out.append(String(ch)) }
        }
        return out
    }

    // MARK: Scoring

    static func devoiced(_ mora: String) -> String { String(mora.map { unvoiced[$0] ?? $0 }) }

    static func subCost(_ t: String, _ s: String) -> Double {
        if t == s { return 0 }
        if devoiced(t) == devoiced(s) { return voicingCost }
        let pair: Set<String> = [t, s]
        if pair == ["じ", "ぢ"] || pair == ["ず", "づ"] || pair == ["お", "を"] { return 0 }
        return 1
    }

    /// Cost of a mora being extra or missing, given the mora before it.
    static func indelCost(_ mora: String, _ prev: String?) -> Double {
        if mora == "っ" || mora == "ー" { return lengthCost }
        if mora == "ん" { return nCost }
        if let prev, let last = prev.last, let v = vowelOf[last], ["あ", "い", "う", "え", "お"].contains(mora) {
            let same: [Character: String] = ["a": "あ", "i": "い", "u": "う", "e": "え", "o": "お"]
            if mora == same[v] || (v == "o" && mora == "う") || (v == "e" && mora == "い") { return lengthCost }
        }
        return 1
    }

    static func editDistance(_ t: [String], _ s: [String]) -> Double {
        let n = t.count, m = s.count
        var d = [[Double]](repeating: [Double](repeating: 0, count: m + 1), count: n + 1)
        if n > 0 { for i in 1...n { d[i][0] = d[i - 1][0] + indelCost(t[i - 1], i > 1 ? t[i - 2] : nil) } }
        if m > 0 { for j in 1...m { d[0][j] = d[0][j - 1] + indelCost(s[j - 1], j > 1 ? s[j - 2] : nil) } }
        guard n > 0, m > 0 else { return d[n][m] }
        for i in 1...n {
            for j in 1...m {
                d[i][j] = min(d[i - 1][j] + indelCost(t[i - 1], i > 1 ? t[i - 2] : nil),
                              d[i][j - 1] + indelCost(s[j - 1], j > 1 ? s[j - 2] : nil),
                              d[i - 1][j - 1] + subCost(t[i - 1], s[j - 1]))
            }
        }
        return d[n][m]
    }

    static func score(_ t: [String], _ s: [String]) -> Double {
        let n = t.count, m = s.count
        guard n > 0, m > 0 else { return 0 }
        var best = 0.0
        for size in max(1, n - 1)...(n + 1) {
            for start in 0..<max(1, m - size + 1) {
                let window = Array(s[start..<min(m, start + size)])
                let penalty = extraPenalty * Double(max(0, m - window.count - freeExtraMorae))
                best = max(best, 1 - editDistance(t, window) / Double(n) - penalty)
            }
        }
        return max(0, best)
    }

    /// `target`: the word as written (猫); `targetReading`: its kana (ねこ) from the word data.
    public static func check(target: String, transcript: String, targetReading: String = "",
                             alternates: [String] = []) -> MatchResult {
        let heardText = transcript.precomposedStringWithCompatibilityMapping
        let heard = reading(transcript)
        var best = MatchResult(verdict: .fail, score: 0, bestTarget: "", heardPinyin: [heard])
        var candidates = [(target, targetReading.isEmpty ? reading(target) : toHiragana(targetReading))]
        candidates += alternates.map { ($0, reading($0)) }
        for (written, kana) in candidates {
            if !written.isEmpty, heardText.contains(written.precomposedStringWithCompatibilityMapping) {
                return MatchResult(verdict: .pass, score: 1, bestTarget: written, heardPinyin: [heard])
            }
            if !kana.isEmpty, heard.contains(kana) {
                return MatchResult(verdict: .pass, score: 1, bestTarget: written, heardPinyin: [heard])
            }
            let s = score(morae(kana), morae(heard))
            if s > best.score { best.score = s; best.bestTarget = written }
        }
        best.verdict = best.score >= passScore ? .pass : best.score >= nearScore ? .near : .fail
        return best
    }
}
