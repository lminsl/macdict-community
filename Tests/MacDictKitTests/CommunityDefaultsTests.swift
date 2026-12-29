import Foundation
import Testing
@testable import MacDictKit

struct CommunityDefaultsTests {
    @Test func providersRequireExplicitConsent() throws {
        let suite = "org.macdict.community.tests." + UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        var settings = AIProviderSettings.load(prefs)
        #expect(settings.enabledOrder.isEmpty)
        #expect(!AIReference.live(defaults: prefs).isSetUp)
        settings.disabled.remove(.codex)
        settings.save(prefs)
        #expect(AIProviderSettings.load(prefs).enabledOrder == [.codex])
        let request = AIRequest(system: "Synthetic test", user: "example", isRefine: true)
        #expect(!CodexCLIProvider.arguments(for: request).contains("--model"))
        #expect(!ClaudeCLIProvider.arguments(system: "Synthetic test").contains("--model"))
    }

    @Test func basicNoteUsesTwoFields() throws {
        let config = AnkiConfig()
        let ref = SenseRef(dictionary: .english, headword: "example")
        let card = PageCard(ref: ref, front: "example", definition: "A sample item")
        let note = try #require(CardMapping.notes(for: card, config: config).first)
        #expect(note.deck == "Default")
        #expect(note.model == "Basic")
        #expect(Set(note.fields.keys) == ["Front", "Back"])
        #expect(note.fields["Front"] == "example")
        #expect(note.fields["Back"]?.contains("A sample item") == true)
        #expect(AnkiConfig.defaultPath.hasSuffix("/MacDict Community/anki.json"))
        #expect(AIKeyStore.service == "org.macdict.community.anthropic")
    }

    @Test func onlineSitesUseHTTPSAndRejectUnknownHosts() throws {
        for site in OnlineDictionary.allCases {
            let link = try #require(site.searchURL(for: "test word"))
            #expect(link.scheme == "https")
            #expect(site.permits(url: link))
            #expect(!site.permits(url: URL(string: "https://example.invalid")!))
        }
    }

    @Test func displayOnlyRatingsDoNotExposeLocalHints() {
        let item = DifficultyItem(anchor: "pv1.s1", label: "phrasal verb: make up", hint: "local-only-fixture")
        let prompt = DifficultyEstimator.prompt(word: "make", dictionary: .english, sections: [], items: [item])
        #expect(prompt.contains(item.anchor))
        #expect(!prompt.contains(item.hint))
    }
}
