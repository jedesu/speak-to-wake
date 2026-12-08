import Foundation
import Testing
@testable import PinyinMatcher

/// Runs the same cases as prototype/test_lang_data.py's matcher checks against the Swift ports.
struct LangCase: Decodable, CustomTestStringConvertible, Sendable {
    let note: String
    let target: String
    let heard: String
    let expect: String
    var reading: String?
    var alternates: [String]?

    var testDescription: String { "\(note): \(target) / \(heard)" }

    static func load(_ file: String) -> [LangCase] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../prototype/\(file)").standardized
        return try! JSONDecoder().decode([LangCase].self, from: Data(contentsOf: url))
    }
}

@Test(arguments: LangCase.load("cases.ko-KR.json"))
func koreanCase(_ c: LangCase) {
    let r = KoreanMatcher.check(target: c.target, transcript: c.heard, alternates: c.alternates ?? [])
    #expect(r.verdict.rawValue == c.expect, "score=\(String(format: "%.2f", r.score))")
}

@Test(arguments: LangCase.load("cases.ja-JP.json"))
func japaneseCase(_ c: LangCase) {
    let r = JapaneseMatcher.check(target: c.target, transcript: c.heard, targetReading: c.reading ?? "",
                                  alternates: c.alternates ?? [])
    #expect(r.verdict.rawValue == c.expect, "score=\(String(format: "%.2f", r.score)) heard=\(r.heardPinyin)")
}

@Test func japaneseReadings() {
    #expect(JapaneseMatcher.reading("ネコ") == "ねこ")
    #expect(JapaneseMatcher.reading("猫") == "ねこ")
    #expect(JapaneseMatcher.reading("コーヒー") == "こーひー")
}

@Test func koreanDigitsBecomeWords() {
    #expect(KoreanMatcher.normalize("3") == Array("삼".unicodeScalars))
}
