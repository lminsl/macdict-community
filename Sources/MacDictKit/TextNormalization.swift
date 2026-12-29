import Foundation

/// String helpers shared by lookup, grouping and trail logic.
public enum TextNormalization {
    /// Syllable dots, stress marks, length marks and similar typographic noise dictionaries put in headwords.
    static let headwordNoise: Set<Character> = ["·", "‧", "ˈ", "ˌ", "ː", "'", "’", "\u{00AD}"]

    /// Lowercased, noise removed, parenthetical hanja/notes removed, whitespace collapsed.
    /// Keeps diacritics (café stays café).
    public static func key(_ s: String) -> String {
        var out = s.replacingOccurrences(of: #"\s*[\(（][^\)）]*[\)）]"#, with: "", options: .regularExpression)
        out.removeAll { headwordNoise.contains($0) }
        out = out.lowercased()
        out = out.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        // “instead of …” / “instead of ...”: the trailing ellipsis stands for the object.
        out = out.replacingOccurrences(of: #"\s*(?:…|\.\.\.)$"#, with: "", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `key` plus diacritic folding (café → cafe, fáult → fault). Hangul is left intact.
    public static func foldedKey(_ s: String) -> String {
        let k = key(s)
        guard !containsHangul(k) else { return k }
        return k.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
    }

    /// The identity of a headword for auto-rewrite jobs and refined files: case, accents, curly vs straight apostrophes and
    /// quotes, width and stray spaces all fold (O’Clock, o'clock and Ö'clock are one word). Hangul is left intact.
    public static func rewriteKey(_ s: String) -> String {
        var t = s.precomposedStringWithCanonicalMapping
        for c in ["\u{2019}", "\u{2018}", "\u{02BC}", "\u{02B9}", "`", "\u{00B4}", "\u{2032}"] { t = t.replacingOccurrences(of: c, with: "'") }
        for c in ["\u{201C}", "\u{201D}", "\u{201E}", "\u{201F}", "\u{00AB}", "\u{00BB}", "\u{2033}"] { t = t.replacingOccurrences(of: c, with: "\"") }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"")))
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard !containsHangul(t) else { return t.lowercased() }
        return t.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
    }

    /// Fold diacritics on any text (for matching a query inside entry text).
    public static func foldText(_ s: String) -> String {
        var t = s
        t.removeAll { headwordNoise.contains($0) }
        if containsHangul(t) { return t.lowercased() }
        return t.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
    }

    public static func containsHangul(_ s: String) -> Bool {
        s.unicodeScalars.contains { isHangul($0) }
    }

    static func isHangul(_ u: Unicode.Scalar) -> Bool {
        (0xAC00...0xD7A3).contains(u.value) || (0x1100...0x11FF).contains(u.value) || (0x3130...0x318F).contains(u.value)
    }

    static func isCJKIdeograph(_ u: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(u.value) || (0x3400...0x4DBF).contains(u.value) || (0xF900...0xFAFF).contains(u.value)
    }

    /// Display form of a headword for chips and rails: strips syllable dots and stress marks
    /// that Korean–English puts on English headwords ("fáult lìne" → "fault line") while
    /// keeping real accents when the folded form is not plain ASCII-like ("café").
    public static func displayHeadword(_ s: String, dictionary: DictionaryID) -> String {
        var t = s
        t.removeAll { $0 == "·" || $0 == "‧" || $0 == "ˈ" || $0 == "ˌ" || $0 == "ː" }
        if dictionary == .koreanEnglish && !containsHangul(t) {
            // Stress marks in Korean–English are acute/grave over vowels. Keep é in words
            // where it is part of the spelling (café, résumé) — those come from NOAD too,
            // so for display we prefer the folded form only when every accent is a stress mark
            // (acute or grave over a, e, i, o, u, y in a multi-syllable compound or stressed word).
            let stressMarked = t.unicodeScalars.contains { "áàéèíìóòúùýỳ".unicodeScalars.contains($0) }
            let otherAccents = t.unicodeScalars.contains { "âêîôûäëïöüçñãõ".unicodeScalars.contains($0) }
            if stressMarked && !otherAccents && !t.hasSuffix("é") {
                t = t.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US"))
            }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Clean a raw text selection into a lookup query: trims whitespace and surrounding
    /// punctuation/quotes, collapses inner whitespace. Returns nil for nothing useful.
    public static let maxLookupLength = 80

    /// A selection with letters that is too long for Look up (the bar says so instead of doing nothing).
    public static func isTooLongForLookup(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > maxLookupLength && t.unicodeScalars.contains { CharacterSet.letters.contains($0) }
    }

    /// Typed search: only whitespace is trimmed (what you type is what is searched: "C++", "-ism").
    public static func typedQuery(_ raw: String) -> String? {
        let t = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= maxLookupLength else { return nil }
        guard t.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else { return nil }
        return t
    }

    /// A typed phrase without the sentence punctuation around it ("give up." → "give up"). One word keeps
    /// its punctuation ("C++", "etc."), as typed.
    public static func phraseQuery(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.contains(" ") else { return t }
        let edge = CharacterSet(charactersIn: ".,!?;:\"“”‘’'()[]…").union(.whitespacesAndNewlines)
        t = t.trimmingCharacters(in: edge)
        return t.contains(where: \.isLetter) ? t : raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func lookupQuery(fromSelection raw: String) -> String? {
        var t = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let edge = CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters)
            .union(.symbols)
            .subtracting(CharacterSet(charactersIn: "-'’"))
        let untrimmed = t
        t = t.trimmingCharacters(in: edge)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "-'’ "))
        // Keep a trailing + or # that belongs to the word (C++, C#, F#).
        if let last = t.last, last.isLetter, let r = untrimmed.range(of: t, options: .backwards) {
            let tail = untrimmed[r.upperBound...].prefix { $0 == "+" || $0 == "#" }
            if !tail.isEmpty { t += tail }
        }
        guard !t.isEmpty, t.count <= maxLookupLength else { return nil }
        guard t.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else { return nil }
        return t
    }
}

/// Web search URL for the selection bar's "Search web".
public enum WebSearch {
    public static func url(for text: String) -> URL? {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        var c = URLComponents(string: "https://www.google.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: q)]
        // URLComponents leaves "+" alone, which Google reads as a space (C++ → C).
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }
}
