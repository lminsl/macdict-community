extension OnlineDictionary {
    /// Only direct interactive searches can trigger a background request. In particular,
    /// a URL, launch restore or trip through History must never submit a word.
    public static func shouldPreloadNaver(_ query: String, via: HistoryVia?, enabled: Bool, offline: Bool) -> Bool {
        guard enabled, !offline, naver.searchURL(for: query) != nil else { return false }
        switch via {
        case .typed, .lookUp, .link, .service: return true
        case .url, .history, nil: return false
        }
    }
}
