import Foundation
import Testing
@testable import MacDictKit

@Suite("Community editorial rules")
struct PublicRefineTests {
    @Test func standaloneDefaults() {
        if ProcessInfo.processInfo.environment["MACDICT_COMMUNITY_RULES_DIR"]?.isEmpty != false {
            #expect(RewriteRules.load() == .builtIn)
        }
        let sample = RewriteSources(ke: [], noad: ["glint | glint | noun a tiny flash of light: I noticed a glint."])
        let plan = FastRewrite(word: "glint", sources: sample)
        #expect(plan.supported)
        #expect(!plan.batches().isEmpty)
    }
    @Test func incompleteCustomRulesFailClosed() {
        #expect(RewriteRules.load(from: nil) == nil)
        let absent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(RewriteRules.load(from: absent) == nil)
    }
}
