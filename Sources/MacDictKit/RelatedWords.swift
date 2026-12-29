import Foundation

/// The "Related words" panel: word family first, then themed groups, then confusable pairs.
/// Candidates come from the dictionaries on this Mac (derivatives, etymology links, synonym boxes,
/// usage notes, spelling neighbours); the optional AI reference only re-orders them and may add a few
/// words of its own, always labelled. Without a network it falls back to the dictionary order.
public struct RelatedWords: Sendable, Equatable {
    public enum Group: String, Sendable, CaseIterable, Codable {
        case family, themed, confusable
        public var title: String {
            switch self {
            case .family: "Word family"
            case .themed: "Themed group"
            case .confusable: "Confusable"
            }
        }
    }

    public struct Item: Sendable, Equatable, Hashable {
        public var word: String
        /// Why it is here: "derivative", "in the origin", "synonym note", "usage note", "spelling neighbour", "AI".
        public var why: String
        /// Suggested by the AI reference rather than found in a dictionary.
        public var fromAI: Bool = false
        public init(word: String, why: String, fromAI: Bool = false) { self.word = word; self.why = why; self.fromAI = fromAI }
    }

    public enum Ordering: Sendable, Equatable {
        /// Dictionary-derived order (no AI, or AI unavailable).
        case dictionary
        /// Ordered by the AI reference.
        case ai
    }

    public var headword: String
    public var family: [Item] = []
    public var themed: [Item] = []
    public var confusable: [Item] = []
    public var ordering: Ordering = .dictionary

    public init(headword: String, family: [Item] = [], themed: [Item] = [], confusable: [Item] = [], ordering: Ordering = .dictionary) {
        self.headword = headword; self.family = family; self.themed = themed; self.confusable = confusable; self.ordering = ordering
    }

    public var isEmpty: Bool { family.isEmpty && themed.isEmpty && confusable.isEmpty }

    public func items(_ g: Group) -> [Item] {
        switch g {
        case .family: family
        case .themed: themed
        case .confusable: confusable
        }
    }

    public var allWords: [String] { (family + themed + confusable).map(\.word) }
}

public enum RelatedWordsFinder {
    /// Candidates from the records of the open word (any of the three dictionaries).
    /// `exists` answers whether a word is a headword (for spelling neighbours); `startsWith` lists
    /// headwords beginning with a stem (for the word family).
    public static func find(headword: String, records: [DictionaryRecord],
                            exists: (String) -> Bool = { _ in false },
                            startsWith: (String) -> [String] = { _ in [] }) -> RelatedWords {
        var r = RelatedWords(headword: headword)
        var seen: Set<String> = [key(headword)]
        func add(_ word: String, _ why: String, to group: RelatedWords.Group) {
            let w = word.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:·-").union(.whitespacesAndNewlines))
                .replacingOccurrences(of: "-", with: "")
            guard w.count >= 2, w.count <= 40, !w.contains(" ") || w.split(separator: " ").count <= 3 else { return }
            let k = key(w)
            guard !seen.contains(k) else { return }
            seen.insert(k)
            let item = RelatedWords.Item(word: w, why: why)
            switch group {
            case .family: r.family.append(item)
            case .themed: r.themed.append(item)
            case .confusable: r.confusable.append(item)
            }
        }

        for rec in records {
            for w in derivatives(html: rec.html) { add(w, "derivative", to: .family) }
            for w in koreanDerived(plainText: rec.plainText) { add(w, "derived word", to: .family) }
        }
        // Korean: the word it is built on (감사하다 → 감사), from the entry's ▷ cross-reference or the -하다/-되다 stem.
        if TextNormalization.containsHangul(headword) {
            for rec in records {
                for w in koreanCrossReferences(html: rec.html) where sharesKoreanStem(w, headword) { add(w, "base word", to: .family) }
            }
            for w in koreanBaseCandidates(headword) where exists(w) { add(w, "base word", to: .family) }
        }
        for rec in records {
            for w in etymologyLinks(html: rec.html) where sharesStem(w, headword) { add(w, "in the origin", to: .family) }
        }
        for w in stemFamily(headword: headword, startsWith: startsWith) { add(w, "same stem", to: .family) }
        for w in baseCandidates(headword) where exists(w) { add(w, "base word", to: .family) }

        for rec in records {
            for w in synonymNote(plainText: rec.plainText) { add(w, "synonym note", to: .themed) }
            for w in koreanSimilar(plainText: rec.plainText) { add(w, "비슷한말", to: .themed) }
        }
        for rec in records {
            for w in usageNoteWords(html: rec.html) where isConfusableCandidate(w, headword: headword) { add(w, "usage note", to: .confusable) }
            for w in koreanOpposite(plainText: rec.plainText) { add(w, "반대말", to: .confusable) }
        }
        for w in spellingNeighbours(headword) where exists(w) { add(w, "spelling neighbour", to: .confusable) }
        return order(r)
    }

    // MARK: Fallback order (no network)

    /// Deterministic order: family by shared-prefix length then length; themed as found;
    /// confusables by edit distance (closest spelling first).
    public static func order(_ r: RelatedWords) -> RelatedWords {
        var o = r
        let hw = key(r.headword)
        o.family = r.family.enumerated().sorted { a, b in
            let pa = commonPrefix(key(a.element.word), hw), pb = commonPrefix(key(b.element.word), hw)
            if pa != pb { return pa > pb }
            let la = a.element.word.count, lb = b.element.word.count
            if la != lb { return la < lb }
            return a.offset < b.offset
        }.map(\.element)
        o.confusable = r.confusable.enumerated().sorted { a, b in
            let da = LookupEngine.editDistance(key(a.element.word), hw), db = LookupEngine.editDistance(key(b.element.word), hw)
            return (da, a.offset) < (db, b.offset)
        }.map(\.element)
        o.ordering = .dictionary
        return o
    }

    /// Applies an AI ordering: `{"family": [...], "themed": [...], "confusable": [...]}`.
    /// Dictionary words keep their notes; words the AI adds are marked `fromAI`; dictionary words the AI
    /// left out stay at the end, so nothing found in a dictionary is ever dropped.
    public static func applyAIOrder(_ r: RelatedWords, json: [String: [String]]) -> RelatedWords {
        var o = RelatedWords(headword: r.headword, ordering: .ai)
        var used: Set<String> = [key(r.headword)]
        let known = Dictionary((r.family + r.themed + r.confusable).map { (key($0.word), $0) }, uniquingKeysWith: { a, _ in a })
        for g in RelatedWords.Group.allCases {
            var list: [RelatedWords.Item] = []
            for w in (json[g.rawValue] ?? []).prefix(12) {
                let k = key(w)
                guard !k.isEmpty, !used.contains(k), w.count <= 40 else { continue }
                used.insert(k)
                list.append(known[k] ?? RelatedWords.Item(word: w.trimmingCharacters(in: .whitespaces), why: "AI", fromAI: true))
            }
            for item in r.items(g) where !used.contains(key(item.word)) {
                used.insert(key(item.word))
                list.append(item)
            }
            switch g {
            case .family: o.family = list
            case .themed: o.themed = list
            case .confusable: o.confusable = list
            }
        }
        return o
    }

    // MARK: Extractors (structure of the dictionary HTML; nothing is changed or stored)

    /// NOAD "DERIVATIVES" block: nobleness, nobly.
    static func derivatives(html: String) -> [String] {
        guard let start = html.range(of: ">DERIVATIVES") else { return [] }
        var seg = String(html[start.upperBound...])
        if let end = seg.range(of: #"class="etym|>PHRASES|>PHRASAL VERBS"#, options: .regularExpression) { seg = String(seg[..<end.lowerBound]) }
        return spans(seg, classPattern: #"l(?: x_xoh)?"#)
    }

    /// Cross-links inside the ORIGIN block (nobility → "see noble").
    static func etymologyLinks(html: String) -> [String] {
        guard let start = html.range(of: #"class="etym"#, options: .regularExpression) else { return [] }
        let seg = String(html[start.upperBound...])
        return matches(seg, #"<a href="x-dictionary:[^"]*" title="([^"]+)""#)
    }

    /// Korean dictionary "파생어 감ː사-히 부사 …" → 감사히 (the length mark ː or : and the - separators dropped).
    /// A 파생어 block may list several (감ː사-하다 … 감ː사-되다 …).
    static func koreanDerived(plainText: String) -> [String] {
        guard let start = plainText.range(of: "파생어") else { return [] }
        let seg = String(plainText[start.upperBound...].prefix(400))
        var out: [String] = []
        for m in matches(seg, #"(?:^|\s)([가-힣ː:]+(?:-[가-힣ː:]+)+)\s+(?:동사|형용사|부사|명사)"#) {
            let w = m.replacingOccurrences(of: "ː", with: "").replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
            if !out.contains(w) { out.append(w) }
        }
        return out
    }

    /// Korean dictionary "▷ 감사(感謝)" links: the title of each cross-reference (ː and - dropped).
    static func koreanCrossReferences(html: String) -> [String] {
        matches(html, #"class="xr"><a href="x-dictionary:[^"]*" title="([^"]+)""#).map {
            $0.replacingOccurrences(of: "ː", with: "").replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
        }.filter { TextNormalization.containsHangul($0) }
    }

    /// 감사하다 → 감사, 행복하다 → 행복, 걱정되다 → 걱정, 사랑스럽다 → 사랑, 조용히 → 조용.
    static func koreanBaseCandidates(_ word: String) -> [String] {
        for suffix in ["스럽다", "롭다", "하다", "되다", "시키다", "히"] where word.hasSuffix(suffix) && word.count - suffix.count >= 1 {
            return [String(word.dropLast(suffix.count))]
        }
        return []
    }

    static func sharesKoreanStem(_ a: String, _ b: String) -> Bool {
        let x = key(a), y = key(b)
        return commonPrefix(x, y) >= min(2, min(x.count, y.count))
    }

    static func koreanSimilar(plainText: String) -> [String] {
        matches(plainText, #"(?:비슷한말|유의어)\s*[:：]?\s*([가-힣]{2,})"#)
    }

    static func koreanOpposite(plainText: String) -> [String] {
        matches(plainText, #"(?:반대말|반의어)\s*[:：]?\s*([가-힣]{2,})"#)
    }

    /// Korean–English "[유의어] 1. fault … 2. foible … 3. weakness …" → the compared words.
    static func synonymNote(plainText: String) -> [String] {
        guard let start = plainText.range(of: "[유의어]") else { return [] }
        let seg = String(plainText[start.upperBound...].prefix(900))
        // Each numbered item starts with the English word being compared.
        var out: [String] = []
        for w in matches(seg, #"(?:^|\s)\d\.\s*([A-Za-z][A-Za-z'-]+)"#) where !out.contains(w) { out.append(w) }
        return out
    }

    /// Function words a usage note sets in bold as grammar ("verbs used with **and** instead of a **to** infinitive").
    static let functionWords: Set<String> = ["a", "an", "the", "and", "or", "but", "nor", "to", "of", "in", "on", "at", "by", "for",
        "with", "from", "as", "that", "which", "who", "whom", "whose", "this", "these", "those", "it", "its", "be", "is", "are", "was",
        "were", "been", "being", "have", "has", "had", "do", "does", "did", "not", "no", "so", "if", "than", "then", "there", "their",
        "they", "he", "she", "we", "you", "i", "me", "him", "her", "us", "them", "my", "your", "our", "his", "will", "would", "shall",
        "should", "can", "could", "may", "might", "must", "up", "out", "off", "over", "into", "onto", "about", "all", "any", "some",
        "one", "ones", "very", "too", "also", "just", "only", "such", "what", "when", "where", "why", "how", "whether", "while"]

    /// A usage-note word worth listing as confusable: a real word, not a function word or a quoted
    /// example around the headword itself ("run and" in run's note).
    static func isConfusableCandidate(_ word: String, headword: String) -> Bool {
        let w = word.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = w.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty, tokens.count <= 2 else { return false }
        if tokens.count == 1 { return !functionWords.contains(w) }
        let head = key(headword)
        return !tokens.contains { key($0) == head } && !tokens.allSatisfy(functionWords.contains)
    }

    /// NOAD USAGE notes: the words in bold (affect ↔ effect).
    static func usageNoteWords(html: String) -> [String] {
        guard let start = html.range(of: ">USAGE") else { return [] }
        var seg = String(html[start.upperBound...])
        if let end = seg.range(of: #"class="etym"#, options: .regularExpression) { seg = String(seg[..<end.lowerBound]) }
        let words = spans(seg, classPattern: "bold").map { $0.lowercased() }
        // effected beside effect: keep the base form only.
        return words.filter { w in !words.contains { b in b != w && w.hasPrefix(b) && ["ed", "s", "es", "ing", "d"].contains(String(w.dropFirst(b.count))) } }
    }

    /// Spelling neighbours worth checking: first vowel swapped (affect → effect), common suffix pairs.
    public static func spellingNeighbours(_ word: String) -> [String] {
        let w = word.lowercased()
        guard w.count >= 4, w.allSatisfy({ $0.isASCII && $0.isLetter }) else { return [] }
        var out: [String] = []
        let vowels: [Character] = ["a", "e", "i", "o", "u"]
        if let first = w.first, vowels.contains(first) {
            for v in vowels where v != first { out.append(String(v) + w.dropFirst()) }
        }
        let pairs = [("ance", "ence"), ("ant", "ent"), ("able", "ible"), ("ary", "ery"), ("cede", "ceed"), ("ise", "ize")]
        for (a, b) in pairs {
            if w.hasSuffix(a) { out.append(String(w.dropLast(a.count)) + b) }
            if w.hasSuffix(b) { out.append(String(w.dropLast(b.count)) + a) }
        }
        // Prefix pairs often confused (elicit / illicit, precede / proceed).
        let prefixes = [("e", "i"), ("e", "il"), ("pre", "pro"), ("pro", "pre"), ("per", "pre"), ("dis", "un")]
        for (a, b) in prefixes where w.hasPrefix(a) && w.count > a.count + 3 { out.append(b + w.dropFirst(a.count)) }
        return out.filter { $0 != w }
    }

    /// Headwords sharing the word's stem (nobility → noble, nobly), from a prefix scan.
    static func stemFamily(headword: String, startsWith: (String) -> [String]) -> [String] {
        let w = headword.lowercased()
        guard w.count >= 5, w.allSatisfy({ $0.isLetter }) else { return [] }
        let stem = familyStem(w)
        guard stem.count >= 4 else { return [] }
        return startsWith(stem).filter { c in
            let k = c.lowercased()
            return !k.contains(" ") && !k.contains("-") && k != w && k.count <= w.count + 4 && k.count >= stem.count
        }.prefix(8).map { $0 }
    }

    /// "nobility" → "nob", "secularism" → "secular", "precarious" → "precari".
    static func familyStem(_ w: String) -> String {
        let suffixes = ["ization", "isation", "ically", "ility", "ality", "ation", "ness", "ment", "ism", "ist", "ity", "ous", "ful", "less",
                        "ive", "ize", "ise", "ing", "ion", "ly", "al", "ed", "er", "es", "e", "y", "s"]
        for s in suffixes where w.hasSuffix(s) && w.count - s.count >= 3 {
            var stem = String(w.dropLast(s.count))
            // nobil- → nob(le): drop a trailing "il" / "ab" left by -ity and -able.
            if s == "ity", stem.hasSuffix("il") { stem = String(stem.dropLast(2)) }
            return stem
        }
        return w
    }

    static func sharesStem(_ a: String, _ b: String) -> Bool {
        commonPrefix(key(a), key(b)) >= 3
    }

    /// Base words a derived word may come from: nobility → noble, ability → able, darkness → dark.
    static func baseCandidates(_ word: String) -> [String] {
        let w = word.lowercased()
        guard w.count >= 6, w.allSatisfy({ $0.isASCII && $0.isLetter }) else { return [] }
        var out: [String] = []
        if w.hasSuffix("ility") { out.append(String(w.dropLast(5)) + "le") }
        if w.hasSuffix("ity") { out.append(String(w.dropLast(3))); out.append(String(w.dropLast(3)) + "e") }
        if w.hasSuffix("ness") { out.append(String(w.dropLast(4))) }
        if w.hasSuffix("ment") { out.append(String(w.dropLast(4))) }
        if w.hasSuffix("ation") { out.append(String(w.dropLast(5)) + "e"); out.append(String(w.dropLast(5))) }
        if w.hasSuffix("ism") { out.append(String(w.dropLast(3))) }
        return out.filter { $0.count >= 3 }
    }

    // MARK: helpers

    static func key(_ s: String) -> String { TextNormalization.foldedKey(s) }

    static func commonPrefix(_ a: String, _ b: String) -> Int { zip(a, b).prefix { $0 == $1 }.count }

    static func spans(_ html: String, classPattern: String) -> [String] {
        matches(html, #"<span[^>]*class="(?:"# + classPattern + #")"[^>]*>([^<]+)<"#).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func matches(_ s: String, _ pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : nil
        }
    }
}

extension LookupEngine {
    /// Related-word candidates for the open word, from every record of that headword in the three dictionaries.
    public func relatedWords(for headword: String, records: [DictionaryRecord]) -> RelatedWords {
        let isLatin = !TextNormalization.containsHangul(headword)
        let backend = self.backend
        let existsIn: DictionaryID = isLatin ? .english : .korean
        var r = RelatedWordsFinder.find(
            headword: headword, records: records,
            exists: { w in
                backend.records(for: w, in: existsIn, method: .exact, limit: 3, includeBodies: false)
                    .contains { TextNormalization.foldedKey(TextNormalization.displayHeadword($0.entryHeadword, dictionary: existsIn)) == TextNormalization.foldedKey(w) }
            },
            startsWith: { stem in isLatin ? self.startsWith(stem, dictionaries: [.english], limit: 40) : [] })
        // The base word's own derivatives belong to the family too (nobility → noble → nobly, nobleness).
        if isLatin, let base = r.family.first(where: { $0.why == "base word" || $0.why == "in the origin" })?.word {
            var seen = Set(r.allWords.map(TextNormalization.foldedKey) + [TextNormalization.foldedKey(headword)])
            for rec in backend.records(for: base, in: .english, method: .exact, limit: 3, includeBodies: true)
            where TextNormalization.foldedKey(rec.entryHeadword) == TextNormalization.foldedKey(base) {
                for w in RelatedWordsFinder.derivatives(html: rec.html) where !seen.contains(TextNormalization.foldedKey(w)) {
                    seen.insert(TextNormalization.foldedKey(w))
                    r.family.append(RelatedWords.Item(word: w, why: "derivative of \(base)"))
                }
            }
            r = RelatedWordsFinder.order(r)
        }
        return r
    }

    /// Every record whose entry headword is `headword`, across the three dictionaries (for Related words).
    public func records(forHeadword headword: String) -> [DictionaryRecord] {
        var out: [DictionaryRecord] = []
        for d in DictionaryID.allCases where available.contains(d) {
            // The Korean dictionary lists the nouns a -하다 word comes from first (감사 甘死, 勘査 … then 감사하다 感謝-).
            out += backend.records(for: headword, in: d, method: .exact, limit: d == .english ? 6 : 16, includeBodies: true)
                .filter { TextNormalization.foldedKey($0.entryHeadword) == TextNormalization.foldedKey(headword) }
        }
        return out
    }
}
