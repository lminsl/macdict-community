import Foundation

/// The WebKit reader may follow only direct first-party HTTPS navigation. JavaScript
/// finds an entry in document order; Swift validates the returned URL independently.
public enum OnlineDictionary: String, CaseIterable, Identifiable, Sendable {
    case naver, merriamWebster
    public var id: String { rawValue }
    public var title: String { self == .naver ? "Naver" : "Merriam-Webster" }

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
        if self == .merriamWebster { return url.path.hasPrefix("/dictionary/") && url.path.count > "/dictionary/".count }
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
