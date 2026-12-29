import Foundation

/// Why the shown headword differs from what was typed.
public struct Resolution: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        /// DictionaryServices mapped an inflected English form (went → go).
        case inflection(String)          // e.g. "its past tense"
        /// Spelling variant (colour → color).
        case variant(String)             // e.g. "the British spelling"
        /// Accents were added (cafe → café).
        case accents
        /// Korean conjugated/particle form reduced to the dictionary form by MacDict's fallback.
        case koreanDictionaryForm(String) // e.g. "a past form"
        /// Generic "is a form of".
        case form
    }

    public var query: String
    public var headword: String
    public var kind: Kind
    /// Whether an exact search for `query` can show something different.
    public var offersExactSearch: Bool
    /// The entry the form was found inside, when it is not its own headword (공부하다 in 공부).
    public var entry: String?

    public init(query: String, headword: String, kind: Kind, offersExactSearch: Bool) {
        self.query = query
        self.headword = headword
        self.kind = kind
        self.offersExactSearch = offersExactSearch
    }

    /// One-line banner text. Parts are split so the UI can bold the headword.
    public var bannerParts: (lead: String, headword: String, tail: String) {
        switch kind {
        case .inflection(let why):
            if let entry { return ("Showing ", headword, " in the entry for \(entry). “\(query)” is \(why).") }
            return ("Showing ", headword, ". “\(query)” is \(why).")
        case .variant(let why):
            return ("Showing ", headword, ". “\(query)” is \(why).")
        case .accents:
            return ("Matched ", headword, ". Accents are optional when you type.")
        case .koreanDictionaryForm(let why):
            if let entry { return ("Showing ", headword, " in the entry for \(entry). “\(query)” is \(why).") }
            return ("Showing the dictionary form ", headword, ". “\(query)” is \(why).")
        case .form:
            // Neutral wording: phrases, names, hanja spellings and derived words land here too.
            return ("Found “\(query)” in the entry for ", headword, ".")
        }
    }

    public var bannerText: String {
        let p = bannerParts
        return p.lead + p.headword + p.tail
    }
}

/// Reads the dictionary's own text to say how `query` relates to `headword`.
public enum InflectionExplainer {
    private static let labels: [(String, Resolution.Kind)] = [
        ("third singular present", .inflection("its third-person singular")),
        ("third person singular present", .inflection("its third-person singular")),
        ("present participle", .inflection("its present participle")),
        ("past participle", .inflection("its past participle")),
        ("past", .inflection("its past tense")),
        ("plural", .inflection("its plural")),
        ("comparative", .inflection("its comparative")),
        ("superlative", .inflection("its superlative")),
        ("British English", .variant("the British spelling")),
        ("chiefly British", .variant("the British spelling")),
        ("《영》", .variant("the British spelling")),
        ("《미》", .variant("the American spelling")),
        ("also", .variant("a variant spelling")),
    ]

    /// Kind of relation, from the entry text of `headword` that DictionaryServices returned for `query`.
    public static func explain(query: String, headword: String, entryTexts: [String]) -> Resolution.Kind {
        let q = TextNormalization.foldText(query)
        let h = TextNormalization.foldText(headword)
        if TextNormalization.foldedKey(query) == TextNormalization.foldedKey(headword) {
            return TextNormalization.key(query) == TextNormalization.key(headword) ? .form : .accents
        }
        if q == h { return .form }
        for text in entryTexts {
            let head = TextNormalization.foldText(String(text.prefix(700)))
            for (label, kind) in labels {
                let l = TextNormalization.foldText(label)
                // label, optional "and"/";" lists, then the query as a whole word.
                let pattern = "\(NSRegularExpression.escapedPattern(for: l))[\\s;:,(]+(?:[a-z ]+ and )?\(NSRegularExpression.escapedPattern(for: q))(?![a-z])"
                if head.range(of: pattern, options: .regularExpression) != nil {
                    return kind
                }
            }
        }
        // Plain heuristics when the dictionary gives no label.
        guard isRegularForm(query, of: headword) || q.hasPrefix(String(h.prefix(2))) else { return .form }
        if q.hasSuffix("ies") || (q.hasSuffix("s") && !h.hasSuffix("s")) { return .inflection("a plural or -s form") }
        if q.hasSuffix("ed") { return .inflection("its past tense") }
        if q.hasSuffix("ing") { return .inflection("its -ing form") }
        if isRegularForm(query, of: headword) {
            if q.hasSuffix("est") { return .inflection("its superlative") }
            if q.hasSuffix("er") { return .inflection("its comparative") }
        }
        return .form
    }

    /// Whether the entry text mentions the typed form (filters DCS's sibling homonyms:
    /// "went" maps to both go¹ and go², but only go¹ lists "went"). Korean derived words are
    /// written with a hyphen inside the base entry ("공부-하다", "조용-히"), so for Hangul the
    /// text is also matched with hyphens removed.
    public static func entryMentions(_ query: String, in text: String) -> Bool {
        let q = TextNormalization.foldText(query)
        guard !q.isEmpty else { return false }
        let t = TextNormalization.foldText(text)
        let pattern = "(?<![\\p{L}])\(NSRegularExpression.escapedPattern(for: q))(?![\\p{L}])"
        if t.range(of: pattern, options: .regularExpression) != nil { return true }
        if TextNormalization.containsHangul(q) {
            let dehyphenated = t.replacingOccurrences(of: #"(?<=\p{L})[-‐∼~](?=\p{L})"#, with: "", options: .regularExpression)
            return dehyphenated.range(of: pattern, options: .regularExpression) != nil
        }
        return false
    }

    /// Whether `form` is a regular English inflection of `base` (cats, boxes, studies, walked,
    /// stopped, tried, taller, happiest, making…). NOAD does not spell out regular forms, so
    /// these are accepted without the entry having to mention them.
    public static func isRegularForm(_ form: String, of base: String) -> Bool {
        regularBases(of: form).contains(TextNormalization.foldedKey(base))
    }

    /// Possible bases of a regularly inflected English word (colours → colour, stopped → stop,
    /// studies → study, making → make). Over-generates; callers check against real entries.
    public static func regularBases(of form: String) -> Set<String> {
        let f = TextNormalization.foldedKey(form)
        guard f.count >= 3, f.allSatisfy({ $0.isLetter && $0.isASCII }) else { return [] }
        var out = Set<String>()
        func strip(_ suffix: String) -> String? {
            guard f.hasSuffix(suffix), f.count - suffix.count >= 2 else { return nil }
            return String(f.dropLast(suffix.count))
        }
        func undouble(_ stem: String) -> String? {
            guard stem.count >= 3, let last = stem.last, stem.dropLast().last == last, !"aeiouslz".contains(last) else { return nil }
            return String(stem.dropLast())
        }
        for y in ["ies", "ied", "ier", "iest"] { if let s = strip(y) { out.insert(s + "y") } }
        if f.hasSuffix("ying"), f.count >= 5 { out.insert(String(f.dropLast(4)) + "ie") } // dying → die
        if let s = strip("es") { out.insert(s) }
        if let s = strip("s"), !f.hasSuffix("ss") { out.insert(s) }
        for (suffix, eForm) in [("ed", "d"), ("er", "r"), ("est", "st")] {
            if let s = strip(suffix) { out.insert(s); if let u = undouble(s) { out.insert(u) } }
            if let s = strip(eForm), s.hasSuffix("e") { out.insert(s) }
        }
        if let s = strip("ing") { out.insert(s); out.insert(s + "e"); if let u = undouble(s) { out.insert(u) } }
        out.remove(f)
        return out
    }

    /// Which part of speech a resolved form points at, for trimming the rail (went → verb rows).
    public enum POSHint: Sendable, Hashable { case verb, noun, adjective }

    public static func posHint(for kind: Resolution.Kind) -> POSHint? {
        guard case .inflection(let why) = kind else { return nil }
        if why.contains("past") || why.contains("participle") || why.contains("third-person") || why.contains("-ing") { return .verb }
        if why == "its plural" { return .noun }
        if why.contains("comparative") || why.contains("superlative") { return .adjective }
        return nil
    }
}
