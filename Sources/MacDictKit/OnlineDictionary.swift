import Foundation

/// The WebKit reader may follow only direct first-party HTTPS navigation. JavaScript
/// finds an entry in document order; Swift validates the returned URL independently.
public enum OnlineDictionary: String, CaseIterable, Identifiable, Sendable {
    case naver, merriamWebster, oxford, britannica, collins
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .naver: "Naver"
        case .merriamWebster: "Merriam-Webster"
        case .oxford: "Oxford Learner’s"
        case .britannica: "Britannica"
        case .collins: "Collins"
        }
    }

    private func escaped(_ query: String) -> String? {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, term != ".", term != "..", term.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return term.addingPercentEncoding(withAllowedCharacters: safe)
    }

    public func searchURL(for query: String) -> URL? {
        guard let term = escaped(query) else { return nil }
        switch self {
        case .naver: return URL(string: "https://search.naver.com/search.naver?query=" + term)
        case .oxford: return URL(string: "https://www.oxfordlearnersdictionaries.com/search/english/?q=" + term)
        case .britannica: return URL(string: "https://www.britannica.com/dictionary/" + term)
        case .collins:
            // The publisher uses a lowercased, hyphenated path for phrases.
            let slug = query.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: "-")
            guard let path = escaped(slug) else { return nil }
            return URL(string: "https://www.collinsdictionary.com/dictionary/english/" + path)
        case .merriamWebster: return URL(string: "https://www.merriam-webster.com/dictionary/" + term)
        }
    }

    public func fallbackURL(for query: String) -> URL? {
        guard self == .naver, let term = escaped(query) else { return nil }
        let korean = query.range(of: #"[가-힣ㄱ-ㅎㅏ-ㅣᄀ-ᇿ]"#, options: .regularExpression) != nil
        let host = korean ? "ko.dict.naver.com" : "en.dict.naver.com"
        return URL(string: "https://" + host + "/#/search?range=all&query=" + term)
    }

    public func permits(url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        switch self {
        case .naver:
            if host == "search.naver.com" { return url.path == "/search.naver" }
            return host == "en.dict.naver.com" || host == "ko.dict.naver.com"
        case .oxford: return host == "www.oxfordlearnersdictionaries.com"
        case .britannica: return host == "www.britannica.com" && (url.path == "/dictionary" || url.path.hasPrefix("/dictionary/"))
        case .collins: return host == "www.collinsdictionary.com"
        case .merriamWebster:
            return host == "www.merriam-webster.com" || host == "merriam-webster.com"
        }
    }

    public func isUnifiedSearchPage(_ url: URL) -> Bool {
        self == .naver && permits(url: url) && url.host?.lowercased() == "search.naver.com"
    }

    public func isSearchPage(_ url: URL) -> Bool {
        guard self == .naver, permits(url: url) else { return false }
        return isUnifiedSearchPage(url) || (url.path == "/" && url.fragment?.hasPrefix("/search?") == true)
    }

    public func isEntry(url: URL) -> Bool {
        guard permits(url: url) else { return false }
        let prefix: String
        switch self {
        case .merriamWebster, .britannica: prefix = "/dictionary/"
        case .oxford: prefix = "/definition/english/"
        case .collins: prefix = "/dictionary/english/"
        case .naver: return isNaverEntry(url)
        }
        return url.path.hasPrefix(prefix) && url.path.count > prefix.count
    }

    /// A publisher's ads may still be loading after the definition appears.
    public var entryReadyJavaScript: String {
        let selector: String
        switch self {
        case .naver: return "false"
        case .merriamWebster: selector = ".dtText, .definition, .entry-word-section-container"
        case .oxford: selector = ".sense .def"
        case .britannica: selector = ".def_text, .sense .def"
        case .collins: selector = ".def, .definitions"
        }
        return "Boolean(document.querySelector('h1, .hw_txt')?.innerText.trim() && document.querySelector('\(selector)')?.innerText.trim())"
    }

    private func isNaverEntry(_ url: URL) -> Bool {
        guard url.path == "/", url.query == nil, let fragment = url.fragment else { return false }
        let pair: String
        switch url.host?.lowercased() {
        case "en.dict.naver.com": pair = "enko"
        case "ko.dict.naver.com": pair = "koko"
        default: return false
        }
        return fragment.range(of: "^/entry/" + pair + "/[0-9a-fA-F]{32}$", options: .regularExpression) != nil
    }

    /// Never interpolate the search query. Generic “dictionary” links, alternate language
    /// dictionaries and sponsored redirect URLs are deliberately skipped.
    public var firstEntryJavaScript: String? {
        guard self == .naver else { return nil }
        return #"""
        (() => {
          for (const u of document.querySelectorAll('a[href]')) {
            if (u.protocol !== 'https:' || u.port || u.username || u.password || u.pathname !== '/' || u.search) continue;
            if (u.hostname === 'en.dict.naver.com' && /^#\/entry\/enko\/[a-f0-9]{32}$/i.test(u.hash)) return u.href;
            if (u.hostname === 'ko.dict.naver.com' && /^#\/entry\/koko\/[a-f0-9]{32}$/i.test(u.hash)) return u.href;
          }
          return null;
        })()
        """#
    }
}
