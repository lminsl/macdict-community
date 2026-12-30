import Foundation
import Testing
@testable import MacDictKit

struct OnlineDictionaryTests {
    @Test func publisherRoutes() throws {
        let sites: [(OnlineDictionary, String, String, String)] = [
            (.oxford, "www.oxfordlearnersdictionaries.com", "/search/english/?q=", "/definition/english/attend?q=attend"),
            (.britannica, "www.britannica.com", "/dictionary/", "/dictionary/attend"),
            (.collins, "www.collinsdictionary.com", "/dictionary/english/", "/dictionary/english/attend")
        ]
        for (site, host, route, path) in sites {
            let search = try #require(site.searchURL(for: " A+B & Q/R?#'가 "))
            let term = site == .collins ? "a%2Bb-%26-q%2Fr%3F%23%27%EA%B0%80" : "A%2BB%20%26%20Q%2FR%3F%23%27%EA%B0%80"
            #expect(search.absoluteString == "https://" + host + route + term)
            #expect(site.permits(url: search))
            #expect(site.firstEntryJavaScript == nil)
            #expect(site.fallbackURL(for: "attend") == nil)
            let entry = try #require(URL(string: "https://" + host + path))
            #expect(site.isEntry(url: entry))
            for other in OnlineDictionary.allCases where other != site { #expect(!other.permits(url: entry)) }
            for base in ["http://" + host, "https://" + host + ".example", "https://user@" + host, "https://" + host + ":8443"] {
                let unsafe = try #require(URL(string: base + path))
                #expect(!site.permits(url: unsafe))
                #expect(!site.isEntry(url: unsafe))
            }
            let home = try #require(URL(string: "https://" + host + "/"))
            #expect(!site.isEntry(url: home))
        }
    }
}
