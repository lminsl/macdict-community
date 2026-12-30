import Foundation
import Testing
@testable import MacDictKit

struct DailyVocabularyTests {
    @Test("Daily vocabulary follows local midnight and keeps the latest spelling across dictionaries and homonyms")
    func dailyVocabulary() throws {
        let s = try PageStore(path: ":memory:")
        var local = Calendar(identifier: .gregorian)
        local.timeZone = try #require(TimeZone(secondsFromGMT: 9 * 3600))
        let midnight = try #require(local.date(from: DateComponents(year: 2026, month: 11, day: 11)))
        try s.recordHistory([
            HistoryVisit(dictionary: .english, headword: "yesterday", homonym: 0, via: .typed, at: midnight.addingTimeInterval(-1)),
            HistoryVisit(dictionary: .english, headword: "bear", homonym: 1, via: .typed, at: midnight),
            HistoryVisit(dictionary: .english, headword: "take off", homonym: 0, via: .link, at: midnight.addingTimeInterval(1)),
            HistoryVisit(dictionary: .koreanEnglish, headword: "Bear", homonym: 2, via: .lookUp, at: midnight.addingTimeInterval(2)),
        ], calendar: local)
        let today = try s.vocabulary(on: midnight, calendar: local)
        #expect(today.map(\.headword) == ["Bear", "take off"])
        #expect(today.first?.dictionary == .koreanEnglish)
        #expect(try s.vocabulary(on: midnight.addingTimeInterval(86400), calendar: local).isEmpty)
        let cleared = midnight.addingTimeInterval(10)
        _ = try s.clearHistory(at: cleared)
        #expect(try s.vocabulary(on: midnight, calendar: local).isEmpty)
        _ = try s.restoreHistory(clearedAt: cleared)
        #expect(try s.vocabulary(on: midnight, calendar: local).map(\.headword) == ["Bear", "take off"])
    }
}
