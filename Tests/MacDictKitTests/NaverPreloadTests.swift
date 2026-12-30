import Testing
@testable import MacDictKit

struct NaverPreloadTests {
    @Test func onlyCommittedInteractiveSearches() {
        for via in HistoryVia.allCases {
            let expected = [HistoryVia.typed, .lookUp, .link, .service].contains(via)
            #expect(OnlineDictionary.shouldPreloadNaver("look up", via: via, enabled: true, offline: false) == expected)
            #expect(!OnlineDictionary.shouldPreloadNaver("look up", via: via, enabled: false, offline: false))
            #expect(!OnlineDictionary.shouldPreloadNaver("look up", via: via, enabled: true, offline: true))
        }
        #expect(!OnlineDictionary.shouldPreloadNaver("word", via: nil, enabled: true, offline: false))
        #expect(!OnlineDictionary.shouldPreloadNaver("   ", via: .typed, enabled: true, offline: false))
    }
}
