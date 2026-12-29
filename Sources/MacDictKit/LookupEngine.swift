import Foundation

/// What the user asked for.
public struct LookupRequest: Sendable, Hashable {
    public var query: String
    /// "Search “went” exactly": only entries whose own headword is what was typed.
    public var exactOnly: Bool
    /// Override the routing (e.g. "Open in Korean–English" for a Korean word).
    public var dictionaries: [DictionaryID]?

    public init(query: String, exactOnly: Bool = false, dictionaries: [DictionaryID]? = nil) {
        self.query = query
        self.exactOnly = exactOnly
        self.dictionaries = dictionaries
    }
}

public enum Routing: Sendable, Hashable {
    /// Latin script: Korean–English first, then English.
    case english
    /// Hangul: the Korean dictionary only.
    case korean

    public static func of(_ query: String) -> Routing {
        TextNormalization.containsHangul(query) ? .korean : .english
    }

    public var defaultDictionaries: [DictionaryID] {
        switch self {
        case .english: [.koreanEnglish, .english]
        case .korean: [.korean]
        }
    }
}

/// One row in the results rail.
public struct ResultItem: Sendable, Hashable, Identifiable {
    public var id: String
    public var dictionary: DictionaryID
    /// Index into `LookupOutcome.records`.
    public var recordIndex: Int
    public var headword: String
    public var homonymNumber: Int?
    public var partOfSpeech: String?
    /// Which `d:pos` element in the entry this row starts at (nil = top of the entry).
    public var posElementIndex: Int?
    public var gloss: String
    public var hanja: String?

    /// "bear¹" style label.
    public var headwordWithSuperscript: String {
        guard let n = homonymNumber else { return headword }
        return headword + Self.superscript(n)
    }

    static func superscript(_ n: Int) -> String {
        let digits: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
        return String(String(n).compactMap { digits[$0] })
    }
}

public struct ResultGroup: Sendable, Hashable, Identifiable {
    public var dictionary: DictionaryID
    public var items: [ResultItem]
    public var id: String { dictionary.rawValue }
    /// The rail shows this many before "Show all N".
    public static let visibleLimit = 3
    /// Rows shown before "Show all N", chosen by the engine (every homonym gets a row first;
    /// after an inflection only the matching part of speech). Nil = the first three.
    public var visible: [ResultItem]? = nil
    public var visibleItems: [ResultItem] { visible ?? Array(items.prefix(Self.visibleLimit)) }
    public var hasMore: Bool { items.count > visibleItems.count }

    /// The "Show all N" link. When rows were held back because they are other parts of speech of
    /// what is shown (went → go v.; go n. and go adj. hidden), it says so: "Also n., adj.".
    public var moreLabel: String {
        let shownIDs = Set(visibleItems.map(\.id))
        let hidden = items.filter { !shownIDs.contains($0.id) }
        let shownHeads = Set(visibleItems.map { LookupEngine.foldCaseKept($0.headword) })
        if visibleItems.count < Self.visibleLimit, !hidden.isEmpty,
           hidden.allSatisfy({ shownHeads.contains(LookupEngine.foldCaseKept($0.headword)) }) {
            var labels: [String] = []
            // One abbreviation style in every dictionary (NOAD says "noun", Korean–English "n.").
            let short = ["noun": "n.", "verb": "v.", "adjective": "adj.", "adverb": "adv.", "preposition": "prep.",
                         "conjunction": "conj.", "pronoun": "pron.", "exclamation": "int.", "determiner": "det."]
            for l in hidden.compactMap(\.partOfSpeech).map({ short[$0.lowercased()] ?? $0 }) where !labels.contains(l) { labels.append(l) }
            if !labels.isEmpty, labels.count == hidden.count || labels.count <= 3 { return "Also " + labels.joined(separator: ", ") }
        }
        return "Show all \(items.count)"
    }

    /// Picks the visible rows: the first row of each homonym (in order), then further
    /// part-of-speech rows, up to `limit`; shown in rail order. With a hint (went → verb),
    /// only rows of that part of speech are shown when there are any.
    /// `including` (the entry that opens first) is always one of the visible rows.
    static func visibleRows(_ items: [ResultItem], hint: InflectionExplainer.POSHint?, limit: Int = visibleLimit, including: ResultItem? = nil) -> [ResultItem] {
        var pool = items
        if let hint {
            let matching = items.filter { posMatches($0.partOfSpeech, hint) }
            if !matching.isEmpty { pool = matching }
        }
        var chosen = Set<String>()
        var seenRecords = Set<Int>()
        // Each distinct headword first (들었다 → 들다 *and* 듣다), then each homonym, then more rows.
        var seenHeadwords = Set<String>()
        if let including, items.contains(including) {
            chosen.insert(including.id)
            seenRecords.insert(including.recordIndex)
            seenHeadwords.insert(LookupEngine.foldCaseKept(including.headword))
        }
        for item in pool where chosen.count < limit && !seenHeadwords.contains(LookupEngine.foldCaseKept(item.headword)) {
            seenHeadwords.insert(LookupEngine.foldCaseKept(item.headword))
            seenRecords.insert(item.recordIndex)
            chosen.insert(item.id)
        }
        for item in pool where chosen.count < limit && !seenRecords.contains(item.recordIndex) {
            seenRecords.insert(item.recordIndex)
            chosen.insert(item.id)
        }
        for item in pool where chosen.count < limit { chosen.insert(item.id) }
        return items.filter { chosen.contains($0.id) }
    }

    static func posMatches(_ label: String?, _ hint: InflectionExplainer.POSHint) -> Bool {
        guard let l = label?.lowercased() else { return false }
        switch hint {
        case .verb: return l.hasPrefix("v.") || l.hasPrefix("verb") || l.contains("동사")
        case .noun: return l.hasPrefix("n.") || l.hasPrefix("noun") || l.hasPrefix("명사")
        case .adjective: return l.hasPrefix("adj") || l.contains("형용사")
        }
    }
}

/// Result of one lookup: everything the reading screen needs.
public struct LookupOutcome: Sendable, Hashable {
    public var request: LookupRequest
    public var routing: Routing
    public var searched: [DictionaryID]
    /// Deduplicated entry records referenced by the items.
    public var records: [DictionaryRecord]
    /// Exact headwords and homonyms, one group per dictionary in routing order.
    public var groups: [ResultGroup]
    /// Folded "Starts with" group (fault line, faulty, …), never mixed into `groups`.
    public var startsWith: [String]
    /// When the query is a headword *and* an inflected form of another word (saw → see).
    public var alsoFormOf: [String]
    /// Other entries that list the query but are not inflections of it (lead → lede, a related spelling).
    public var relatedEntries: [String] = []
    /// Why the shown headword differs from the query (went → go, 먹었다 → 먹다, colour → color).
    public var resolution: Resolution?
    /// "Did you mean" for the No-entry state.
    public var suggestions: [String]
    /// Shortened stem for the No-entry "Starts with “serend…”" button.
    public var startsWithStem: String?
    /// Records shown because of a resolution.
    public var resolvedRecords: Set<Int> = []
    /// Each resolved record's own banner, built from that record's headword and text
    /// (knives → knife and → hunting knife get different wording).
    public var bannersByRecord: [Int: Resolution] = [:]

    public var query: String { request.query }
    public var isEmpty: Bool { groups.allSatisfy { $0.items.isEmpty } }
    public var allItems: [ResultItem] { groups.flatMap(\.items) }
    public var firstItem: ResultItem? { allItems.first }

    public func record(for item: ResultItem) -> DictionaryRecord { records[item.recordIndex] }

    /// Other homonyms of the same headword in the same dictionary (one item per record),
    /// including `item`'s own record. Empty when there is only one.
    public func homonyms(of item: ResultItem) -> [ResultItem] {
        guard let group = groups.first(where: { $0.dictionary == item.dictionary }) else { return [] }
        let key = LookupEngine.foldCaseKept(item.headword)
        var seen = Set<Int>()
        let list = group.items.filter { other in
            guard LookupEngine.foldCaseKept(other.headword) == key, !seen.contains(other.recordIndex) else { return false }
            seen.insert(other.recordIndex)
            return true
        }
        return list.count >= 2 ? list : []
    }

    /// The one-line banner to show above `item`'s entry, if any.
    public func banner(for item: ResultItem) -> Resolution? {
        if let r = bannersByRecord[item.recordIndex] { return r }
        let itemKey = TextNormalization.foldedKey(item.headword)
        if let r = resolution, r.entry == nil, TextNormalization.foldedKey(r.headword) == itemKey { return r }
        if let r = bannersByRecord.values.first(where: { $0.entry == nil && TextNormalization.foldedKey($0.headword) == itemKey }) { return r }
        let q = request.query
        if !request.exactOnly, TextNormalization.foldedKey(item.headword) == TextNormalization.foldedKey(q),
           LookupEngine.foldCaseKept(item.headword) == LookupEngine.foldCaseKept(q),
           TextNormalization.key(item.headword) != TextNormalization.key(q) {
            return Resolution(query: q, headword: item.headword, kind: .accents, offersExactSearch: true)
        }
        return nil
    }

    /// The entry to open first. Rail order stays DCS order, but among homonyms of the first
    /// headword: when the lookup came from inside an entry, the homonym that shares the most
    /// words with that entry (하자 from 결점 → 瑕疵, not 何者); otherwise, in the Korean
    /// dictionary (numbered by origin, not frequency), the fullest entry (먹다² “eat”, not 먹다¹).
    public func defaultItem(in dictionary: DictionaryID? = nil, context: String? = nil) -> ResultItem? {
        let group = dictionary.flatMap { d in groups.first { $0.dictionary == d } } ?? groups.first
        guard let group, let first = group.items.first else { return firstItem }
        let candidates = homonyms(of: first)
        guard candidates.count >= 2 else { return first }
        if let context, !context.isEmpty {
            let contextTokens = Self.tokens(context)
            let scored = candidates.map { item -> (ResultItem, Int) in
                var own = Self.tokens(record(for: item).plainText)
                own.remove(TextNormalization.foldText(item.headword))
                return (item, own.intersection(contextTokens).count)
            }.sorted { $0.1 > $1.1 }
            if let best = scored.first, best.1 > 0, best.1 > scored[1].1 { return best.0 }
        }
        if group.dictionary == .korean {
            // Fullest entry, but never an archaic (〈옛말〉) or cross-reference stub when a real one exists.
            let real = candidates.filter { !LookupEngine.isCrossReferenceStub(record(for: $0)) }
            let pool = real.isEmpty ? candidates : real
            return pool.max { record(for: $0).plainText.count < record(for: $1).plainText.count } ?? first
        }
        return first
    }

    /// Dictionary boilerplate and function words that say nothing about meaning.
    static let tokenStopwords: Set<String> = [
        "순화어는", "순화어", "높임말", "낮춤말", "파생어", "준말", "본말", "비슷한말", "반대말", "참고", "명사", "동사", "형용사", "부사",
        "자동사", "타동사", "또는", "그런", "어떤", "따위", "등의", "등을", "있는", "없는", "하는", "되는", "하다", "있다", "없다",
        "것", "수", "등", "일", "때", "점", "중", "및", "더", "안", "못", "잘", "이", "그", "저", "또", "곳", "데", "말",
    ]

    /// Content words for overlap scoring: hanja characters, Hangul words of 2+ syllables
    /// (particles trimmed), Latin words of 4+ letters.
    static func tokens(_ text: String) -> Set<String> {
        var out = Set<String>()
        let t = TextNormalization.foldText(String(text.prefix(4000)))
        for u in t.unicodeScalars where TextNormalization.isCJKIdeograph(u) { out.insert(String(u)) }
        for raw in t.split(whereSeparator: { !$0.isLetter }) {
            let w = String(raw)
            if TextNormalization.containsHangul(w) {
                // One-syllable words matter here: cross-references are often a single word (＝ 흠).
                if !tokenStopwords.contains(w) { out.insert(w) }
                if w.count >= 3, let last = w.last, "은는이가을를에의도로과와".contains(last) { out.insert(String(w.dropLast())) }
            } else if w.count >= 4, w.allSatisfy({ $0.isASCII }) {
                out.insert(w)
            }
        }
        return out
    }
}

/// Lookup, grouping and fallback rules. Synchronous; callers run it off the main thread.
public struct LookupEngine: Sendable {
    public var backend: DictionaryBackend
    public var speller: SpellingGuesser
    public var available: Set<DictionaryID>
    public var exactLimit = 40
    public var prefixLimit = 60
    /// Dictionary order for Latin-script queries (Settings: Korean–English first, or English first).
    public var englishOrder: [DictionaryID] = Routing.english.defaultDictionaries

    public init(backend: DictionaryBackend, speller: SpellingGuesser = NoSpellingGuesses(), available: Set<DictionaryID>? = nil) {
        self.backend = backend
        self.speller = speller
        self.available = available ?? backend.availableDictionaries()
    }

    // MARK: Matching tiers

    enum Tier: Int, Comparable {
        case exact = 0          // same letters, same case: resume for resume
        case accentFolded = 1   // same letters once accents are folded: café for cafe, résumé for resume
        case caseInsensitive = 2 // CAFE for cafe
        case resolved = 3       // DCS mapped the query to another headword: went → go
        static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
    }

    static func foldCaseKept(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"\s*[\(（][^\)）]*[\)）]"#, with: "", options: .regularExpression)
        t.removeAll { TextNormalization.headwordNoise.contains($0) }
        if TextNormalization.containsHangul(t) { return t.trimmingCharacters(in: .whitespaces) }
        return t.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
            .trimmingCharacters(in: .whitespaces)
    }

    /// Noise and parentheticals removed, case and accents kept.
    static func caseKept(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"\s*[\(（][^\)）]*[\)）]"#, with: "", options: .regularExpression)
        t.removeAll { TextNormalization.headwordNoise.contains($0) }
        return t.trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping
    }

    /// The index key DCS matched. Two shapes reach us: `headword=went title=go` (the key in
    /// headword, the entry in title) and `headword=cat title="" recordString=cats` (the entry in
    /// headword, the key only in recordString).
    static func indexKey(of record: DictionaryRecord) -> String {
        record.title.trimmingCharacters(in: .whitespaces).isEmpty ? record.recordString : record.headword
    }

    static func tier(of record: DictionaryRecord, query: String) -> Tier? {
        let entry = record.entryHeadword
        let q = query.trimmingCharacters(in: .whitespaces)
        // Korean affix entries without a hyphen in the headword (ㄱ 접미사, 의 접미사).
        if record.dictionary == .korean, !(q.hasPrefix("-") || q.hasSuffix("-")) {
            let pos = EntryMetadata.partsOfSpeech(html: record.html)
            if !pos.isEmpty, pos.allSatisfy({ $0.hasPrefix("접미사") || $0.hasPrefix("접두사") || $0.hasPrefix("어미") }) { return nil }
        }
        if foldCaseKept(entry) == foldCaseKept(query) {
            // Korean–English writes stress as accents (fáult); displayHeadword removes those but keeps é in résumé.
            let shown = caseKept(TextNormalization.displayHeadword(entry, dictionary: record.dictionary))
            return shown == caseKept(query) ? .exact : .accentFolded
        }
        if TextNormalization.foldedKey(entry) == TextNormalization.foldedKey(query) { return .caseInsensitive }
        // Affix entries (i-, -i-) are never what a whole word means.
        if (entry.hasPrefix("-") || entry.hasSuffix("-")) && !(q.hasPrefix("-") || q.hasSuffix("-")) { return nil }
        // The index key must be the query itself (drops "-colour" → unicolor and similar).
        guard TextNormalization.foldedKey(indexKey(of: record)) == TextNormalization.foldedKey(query) else { return nil }
        // DCS maps a form to every homonym of the base word (went → go¹ *and* go² "바둑");
        // keep only entries whose text lists the typed form, or of which it is a regular
        // inflection (NOAD never spells out cats, walked, taller).
        if InflectionExplainer.entryMentions(query, in: record.plainText) { return .resolved }
        // A regular form of the headword, or of a spelling the entry lists (colours → colour, in color).
        let bases = InflectionExplainer.regularBases(of: query)
        guard bases.contains(TextNormalization.foldedKey(entry))
                || bases.contains(where: { $0.count >= 3 && InflectionExplainer.entryMentions($0, in: String(record.plainText.prefix(600))) })
        else { return nil }
        return .resolved
    }

    // MARK: Lookup

    public func lookup(_ request: LookupRequest) -> LookupOutcome {
        lookup(request, lemmatizePhrase: true)
    }

    func lookup(_ request: LookupRequest, lemmatizePhrase: Bool) -> LookupOutcome {
        let query = TextNormalization.phraseQuery(request.query)
        var request = request
        request.query = query
        let routing = Routing.of(query)
        let defaults = routing == .english ? englishOrder : routing.defaultDictionaries
        let dictionaries = (request.dictionaries ?? defaults).filter { available.contains($0) }
        var outcome = LookupOutcome(request: request, routing: routing, searched: dictionaries, records: [], groups: [],
                                    startsWith: [], alsoFormOf: [], resolution: nil, suggestions: [], startsWithStem: nil)
        guard !query.isEmpty, !dictionaries.isEmpty else { return outcome }

        // 1. Exact search per dictionary, deduplicated, tiered.
        var perDict: [(DictionaryID, [(DictionaryRecord, Tier)])] = []
        for dict in dictionaries {
            var raw = backend.records(for: query, in: dict, method: .exact, limit: exactLimit, includeBodies: true)
            // Korean–English files phrases that take an object as “instead of …” (index key
            // “instead of ...”), which an exact search for “instead of” never reaches.
            if query.contains(" "), !request.exactOnly, !query.hasSuffix("…"), !query.hasSuffix("...") {
                raw += backend.records(for: query + " ...", in: dict, method: .exact, limit: 8, includeBodies: true)
            }
            var tiered: [(DictionaryRecord, Tier)] = []
            for r in raw {
                if request.exactOnly {
                    if TextNormalization.key(r.entryHeadword) == TextNormalization.key(query) { tiered.append((r, .exact)) }
                } else if let t = Self.tier(of: r, query: query) {
                    tiered.append((r, t))
                }
            }
            tiered = dedupeTiered(tiered)
            // Stable sort by tier keeps DCS's homonym order inside a tier.
            tiered = tiered.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element)
            perDict.append((dict, tiered))
        }

        // 1b. A phrase a dictionary keeps inside another word's entry ("instead of" sits in NOAD's
        // "instead" as "(instead of) as a substitute…"): when a dictionary found nothing, look in
        // the host entries the other dictionaries found, then in the phrase's own longer words.
        if query.contains(" "), !request.exactOnly, query.split(separator: " ").count <= 5 {
            var hosts: [String] = []
            for (_, tiered) in perDict {
                for (r, _) in tiered {
                    let hw = TextNormalization.foldedKey(TextNormalization.displayHeadword(r.entryHeadword, dictionary: r.dictionary))
                    if !hw.contains(" "), hw != TextNormalization.foldedKey(query), !hosts.contains(hw) { hosts.append(hw) }
                }
            }
            let stop: Set<String> = ["the", "and", "for", "with", "from", "into", "onto", "one's", "oneself", "someone", "something"]
            for t in query.split(separator: " ").map({ TextNormalization.foldedKey(String($0)) }).sorted(by: { $0.count > $1.count })
            where t.count >= 3 && !stop.contains(t) && !hosts.contains(t) { hosts.append(t) }
            for i in perDict.indices where perDict[i].1.isEmpty {
                let dict = perDict[i].0
                var found: [(DictionaryRecord, Tier)] = []
                for host in hosts.prefix(3) {
                    for r in backend.records(for: host, in: dict, method: .exact, limit: 8, includeBodies: true)
                    where TextNormalization.foldedKey(r.entryHeadword) == host
                        && Self.phraseForms(query).contains(where: { Self.phraseOccurs($0, in: r.plainText) })
                        && PhraseFinder.find(query, html: r.html).map({ !$0.isCrossReference }) ?? Self.phraseOccurs(query, in: r.plainText) {
                        if !found.contains(where: { Self.identity($0.0) == Self.identity(r) }) { found.append((r, .resolved)) }
                    }
                    if !found.isEmpty { break }
                }
                perDict[i].1 = found
            }
        }

        // 2. Inflection mode: some dictionary only knows the query as a form of another word.
        let anyResolved = perDict.contains { $0.1.contains { $0.1 == .resolved } }
        let someDictOnlyResolved = perDict.contains { entry in
            entry.1.contains { $0.1 == .resolved } && !entry.1.contains { $0.1 != .resolved }
        }
        let inflectionMode = !request.exactOnly && anyResolved && someDictOnlyResolved

        var chosen: [(DictionaryID, [DictionaryRecord])] = []
        var resolvedIdentities = Set<String>()
        var bannerByIdentity: [String: Resolution] = [:]
        var alsoForms: [String] = []
        var related: [String] = []
        let singleWordQuery = !query.contains(" ")
        for (dict, tiered) in perDict {
            var resolved = tiered.filter { $0.1 == .resolved }.map(\.0)
            // knives → knife before hunting knife: the word itself beats compounds that list the form.
            if singleWordQuery {
                resolved = resolved.enumerated().sorted { x, y in
                    let cx = x.element.entryHeadword.contains(" ") ? 1 : 0, cy = y.element.entryHeadword.contains(" ") ? 1 : 0
                    return (cx, x.offset) < (cy, y.offset)
                }.map(\.element)
            }
            // knives → knife: once the form resolves to the word itself, compounds that merely
            // mention it (hunting knife) are not results for it.
            if singleWordQuery, resolved.contains(where: { !$0.entryHeadword.contains(" ") }) {
                resolved = resolved.filter { !$0.entryHeadword.contains(" ") }
            }
            let exact = tiered.filter { $0.1 != .resolved }.map(\.0)
            if inflectionMode {
                chosen.append((dict, resolved.isEmpty ? exact : resolved))
                for r in resolved { resolvedIdentities.insert(Self.identity(r)) }
            } else {
                chosen.append((dict, exact))
                for r in resolved {
                    let hw = TextNormalization.displayHeadword(r.entryHeadword, dictionary: dict)
                    // A one-letter headword is never what "is" is a form of (I, plural Is).
                    guard hw.count >= 2 else { continue }
                    let seen = (alsoForms + related).contains { TextNormalization.foldedKey($0) == TextNormalization.foldedKey(hw) }
                    guard !seen else { continue }
                    // saw → see is an inflection; lead → lede is only a related spelling.
                    if case .inflection = InflectionExplainer.explain(query: query, headword: hw, entryTexts: [r.plainText]) {
                        alsoForms.append(hw)
                    } else {
                        related.append(hw)
                    }
                }
            }
        }
        if inflectionMode {
            // One banner per headword, worded from that headword's own entries (English first: it labels forms, "past went").
            let resolvedAll = perDict.flatMap { $0.1.filter { $0.1 == .resolved }.map(\.0) }
                .sorted { ($0.dictionary == .english ? 0 : 1) < ($1.dictionary == .english ? 0 : 1) }
            var byHeadword: [String: Resolution] = [:]
            for r in resolvedAll {
                let key = TextNormalization.foldedKey(r.entryHeadword)
                if byHeadword[key] == nil {
                    let headword = TextNormalization.displayHeadword(r.entryHeadword, dictionary: r.dictionary)
                    let texts = resolvedAll.filter { TextNormalization.foldedKey($0.entryHeadword) == key }.map(\.plainText)
                    let kind = InflectionExplainer.explain(query: query, headword: headword, entryTexts: texts)
                    byHeadword[key] = Resolution(query: query, headword: headword, kind: kind, offersExactSearch: true)
                }
                bannerByIdentity[Self.identity(r)] = byHeadword[key]
            }
            outcome.resolution = resolvedAll.first.flatMap { bannerByIdentity[Self.identity($0)] }
        }
        outcome.alsoFormOf = alsoForms
        outcome.relatedEntries = related

        // 3. Korean fallback: 먹었다 → 먹다 (DictionaryServices does not do this itself).
        // An exact hit that is only a cross-reference stub (쉬운 “⇒ 쉰”) gives way to the dictionary form
        // (쉬운 → 쉽다); the stub stays at the end of the list.
        let onlyStubs = !chosen.allSatisfy({ $0.1.isEmpty }) && chosen.allSatisfy { $0.1.allSatisfy(Self.isCrossReferenceStub) }
        if routing == .korean, !request.exactOnly, chosen.allSatisfy({ $0.1.isEmpty }) || onlyStubs {
            if let forms = koreanDictionaryForm(query, dictionaries: dictionaries),
               forms.found.flatMap(\.1).contains(where: { !Self.isCrossReferenceStub($0) }) || !onlyStubs {
                let stubs = chosen
                chosen = forms.found.map { dict, recs in
                    (dict, recs + (stubs.first { $0.0 == dict }?.1 ?? []).filter { s in !recs.contains { Self.identity($0) == Self.identity(s) } })
                }
                for (_, recs) in forms.found {
                    for r in recs {
                        resolvedIdentities.insert(Self.identity(r))
                        let c = forms.candidateFor[Self.identity(r)] ?? forms.first
                        bannerByIdentity[Self.identity(r)] = Self.koreanResolution(query: query, candidate: c, record: r)
                    }
                }
                let firstRecord = forms.found.flatMap(\.1).first
                outcome.resolution = firstRecord.map { Self.koreanResolution(query: query, candidate: forms.first, record: $0) }
            }
        }

        // 3b. A short Korean word that is an exact noun but also a common verb/adjective form
        // (간 肝 / 가다, 가요 歌謠 / 가다, 본 / 보다): the exact entry still opens first, and the
        // verb reading is listed after it so it is one click away.
        if routing == .korean, !request.exactOnly, query.count <= 2, !chosen.allSatisfy({ $0.1.isEmpty }),
           !chosen.contains(where: { $0.1.contains(where: Self.isVerbal) }),
           let forms = koreanDictionaryForm(query, dictionaries: dictionaries, verbReadingsOnly: true) {
            chosen = chosen.map { dict, recs in
                let extra = (forms.found.first { $0.0 == dict }?.1 ?? [])
                    .filter { r in Self.isVerbal(r) && !Self.isCrossReferenceStub(r) && !recs.contains { Self.identity($0) == Self.identity(r) } }
                for r in extra {
                    resolvedIdentities.insert(Self.identity(r))
                    let c = forms.candidateFor[Self.identity(r)] ?? forms.first
                    bannerByIdentity[Self.identity(r)] = Self.koreanResolution(query: query, candidate: c, record: r)
                }
                return (dict, recs + extra)
            }
        }

        // 3c. A phrase whose section in one entry is only a ☞ pointer (Korean–English forward: "look forward to
        // ☞ LOOK숙어") opens the entry that has the real section (look) first.
        if query.contains(" ") {
            chosen = chosen.map { dict, recs in
                let stub = recs.map { PhraseFinder.find(query, html: $0.html)?.isCrossReference == true }
                guard stub.contains(true), stub.contains(false) else { return (dict, recs) }
                return (dict, recs.indices.filter { !stub[$0] }.map { recs[$0] } + recs.indices.filter { stub[$0] }.map { recs[$0] })
            }
        }

        // 4. Build rail items.
        var records: [DictionaryRecord] = []
        var groups: [ResultGroup] = []
        for (dict, recs) in chosen {
            var items: [ResultItem] = []
            let headwordCounts = Dictionary(grouping: recs, by: { Self.foldCaseKept($0.entryHeadword) }).mapValues(\.count)
            for r in recs {
                let index = records.count
                records.append(r)
                if resolvedIdentities.contains(Self.identity(r)) { outcome.resolvedRecords.insert(index) }
                if let b = bannerByIdentity[Self.identity(r)] { outcome.bannersByRecord[index] = b }
                let headword = TextNormalization.displayHeadword(r.entryHeadword, dictionary: dict)
                let number = EntryMetadata.homonymNumber(plainText: r.plainText, headword: r.entryHeadword)
                let showNumber = (headwordCounts[Self.foldCaseKept(r.entryHeadword)] ?? 0) >= 2 ? number : nil
                let hanja = EntryMetadata.hanja(for: r)
                let sections = EntryMetadata.posSections(html: r.html, dictionary: dict)
                if sections.count >= 2 {
                    for (i, s) in sections.enumerated() {
                        items.append(ResultItem(id: "\(dict.rawValue)#\(index)#\(i)", dictionary: dict, recordIndex: index, headword: headword,
                                                homonymNumber: showNumber, partOfSpeech: s.label, posElementIndex: i == 0 ? nil : s.elementIndex,
                                                gloss: EntryMetadata.gloss(for: r, elementIndex: s.elementIndex), hanja: hanja))
                    }
                } else {
                    items.append(ResultItem(id: "\(dict.rawValue)#\(index)#0", dictionary: dict, recordIndex: index, headword: headword,
                                            homonymNumber: showNumber, partOfSpeech: sections.first?.label, posElementIndex: nil,
                                            gloss: EntryMetadata.gloss(for: r, elementIndex: sections.first?.elementIndex), hanja: hanja))
                }
            }
            if !items.isEmpty {
                // The part-of-speech hint comes from this group's own first banner (went → verb rows).
                let hint = recs.first.flatMap { bannerByIdentity[Self.identity($0)] }.flatMap { InflectionExplainer.posHint(for: $0.kind) }
                    ?? outcome.resolution.flatMap { InflectionExplainer.posHint(for: $0.kind) }
                groups.append(ResultGroup(dictionary: dict, items: items, visible: ResultGroup.visibleRows(items, hint: hint)))
            }
        }
        outcome.records = records
        outcome.groups = groups
        if let item = outcome.defaultItem(), let g = outcome.groups.firstIndex(where: { $0.dictionary == item.dictionary }),
           !outcome.groups[g].visibleItems.contains(item) {
            let hint = outcome.bannersByRecord[item.recordIndex].flatMap { InflectionExplainer.posHint(for: $0.kind) }
            outcome.groups[g].visible = ResultGroup.visibleRows(outcome.groups[g].items, hint: hint, including: item)
        }
        // The top banner describes the entry that opens first.
        if let item = outcome.defaultItem(), let b = outcome.bannersByRecord[item.recordIndex] { outcome.resolution = b }

        // 5. Inflected phrase (gave up → give up): lemmatize the first word and retry.
        if outcome.isEmpty, lemmatizePhrase, !request.exactOnly, routing == .english,
           let phrased = phraseWithBaseHead(request, dictionaries: dictionaries) {
            return phrased
        }

        // 6. Starts-with (folded, never mixed into exact results) or No-entry suggestions.
        if outcome.isEmpty {
            let s = suggestions(for: query, dictionaries: dictionaries)
            outcome.suggestions = s.words
            outcome.startsWithStem = s.stem
            // Mixed input ("학교 school"): offer each word on its own.
            let tokens = query.split(separator: " ").map(String.init)
            if tokens.count >= 2, TextNormalization.containsHangul(query),
               query.unicodeScalars.contains(where: { $0.isASCII && CharacterSet.letters.contains($0) }) {
                let ordered = tokens.filter(TextNormalization.containsHangul) + tokens.filter { !TextNormalization.containsHangul($0) }
                outcome.suggestions = Array((ordered + outcome.suggestions).prefix(4))
            }
        } else if !request.exactOnly && outcome.resolution == nil {
            // After a redirect (went → go) the typed word's prefix list is noise.
            let shown = Set(outcome.allItems.map { TextNormalization.foldedKey($0.headword) })
            outcome.startsWith = startsWith(query, dictionaries: dictionaries, excluding: shown)
        }
        return outcome
    }

    /// "gave up" / "looked after" / "giving up": the first word's dictionary form (from DCS's own
    /// form index, then regular -s/-ed/-ing rules) plus the rest of the phrase, when that phrase has an entry.
    func phraseWithBaseHead(_ request: LookupRequest, dictionaries: [DictionaryID]) -> LookupOutcome? {
        let tokens = Self.droppingAuxiliaries(request.query.split(separator: " ").map(String.init))
        guard tokens.count >= 2, tokens.count <= 5, let head = tokens.first, head.count >= 2 else { return nil }
        let headKey = TextNormalization.foldedKey(head)
        var bases: [String] = []
        var texts: [String: [String]] = [:]
        for dict in dictionaries {
            for r in backend.records(for: head, in: dict, method: .exact, limit: 12, includeBodies: true) {
                let base = TextNormalization.foldedKey(r.entryHeadword)
                guard base != headKey, !base.contains(" "), Self.tier(of: r, query: head) == .resolved else { continue }
                if !bases.contains(base) { bases.append(base) }
                texts[base, default: []].append(r.plainText)
            }
        }
        for b in InflectionExplainer.regularBases(of: head).sorted() where !bases.contains(b) { bases.append(b) }
        for base in bases.prefix(8) {
            let phrase = ([base] + tokens.dropFirst()).joined(separator: " ")
            var sub = lookup(LookupRequest(query: phrase, dictionaries: request.dictionaries), lemmatizePhrase: false)
            guard !sub.isEmpty else { continue }
            let kind = InflectionExplainer.explain(query: head, headword: base, entryTexts: texts[base] ?? [])
            let resolution = Resolution(query: request.query, headword: phrase, kind: kind, offersExactSearch: true)
            sub.request = request
            sub.resolution = resolution
            sub.startsWith = []
            sub.resolvedRecords = Set(sub.records.indices)
            sub.bannersByRecord = Dictionary(uniqueKeysWithValues: sub.records.enumerated().map { i, r in
                var b = resolution
                let entry = TextNormalization.displayHeadword(r.entryHeadword, dictionary: r.dictionary)
                if TextNormalization.foldedKey(entry) != TextNormalization.foldedKey(phrase) { b.entry = entry }
                return (i, b)
            })
            if let item = sub.defaultItem(), let b = sub.bannersByRecord[item.recordIndex] { sub.resolution = b }
            return sub
        }
        return nil
    }

    static let haveForms: Set<String> = ["has", "have", "had", "having", "'ve", "'s", "'d"]
    static let beForms: Set<String> = ["is", "are", "was", "were", "been", "being", "am", "be", "'m", "'re"]

    /// A selection with the tense words in front ("has given up", "have been giving up", "was looking forward to"):
    /// the auxiliaries go, so the participle is lemmatized as the phrase's head. A be-form goes only before an -ing
    /// word ("be made of" stays); a have-form not before "to" ("have to"). Two words always stay.
    static func droppingAuxiliaries(_ tokens: [String]) -> [String] {
        var t = tokens
        while t.count >= 3 {
            let w = t[0].lowercased().replacingOccurrences(of: "’", with: "'"), next = t[1].lowercased()
            if haveForms.contains(w), next != "to" { t.removeFirst(); continue }
            if beForms.contains(w), next.hasSuffix("ing") || (next == "being" || next == "been") { t.removeFirst(); continue }
            break
        }
        return t
    }

    /// Drop duplicate records for the same entry, keeping the best tier (DCS returns
    /// colour → colour-stub, color, col·our→color for Korean–English).
    func dedupeTiered(_ tiered: [(DictionaryRecord, Tier)]) -> [(DictionaryRecord, Tier)] {
        var out: [(DictionaryRecord, Tier)] = []
        var seen: [String: Int] = [:]
        for (r, t) in tiered {
            let key = Self.identity(r)
            if let i = seen[key] {
                if t < out[i].1 { out[i] = (r, t) }
                continue
            }
            seen[key] = out.count
            out.append((r, t))
        }
        return out
    }

    static func identity(_ r: DictionaryRecord) -> String {
        r.plainText.isEmpty ? r.entryHeadword + "|" + String(r.html.prefix(4000)) : r.plainText
    }

    /// Drop duplicate records for the same entry (DCS returns colour/col·our/color for one entry).
    func dedupe(_ records: [DictionaryRecord], query: String) -> [DictionaryRecord] {
        var out: [DictionaryRecord] = []
        var seen: [String: Int] = [:]
        for r in records {
            let key = Self.identity(r)
            if let i = seen[key] {
                // Prefer the record whose own headword is the entry headword (cleaner labels).
                if out[i].title.isEmpty == false && r.title.isEmpty { out[i] = r }
                continue
            }
            seen[key] = out.count
            out.append(r)
        }
        return out
    }

    // MARK: Starts with

    /// Headwords that start with the query but are not the query ("fault line", "faulty").
    public func startsWith(_ query: String, dictionaries: [DictionaryID], excluding: Set<String> = [], limit: Int = 30) -> [String] {
        let q = TextNormalization.foldedKey(query)
        guard !q.isEmpty else { return [] }
        var seen = excluding.union([q])
        var words: [String] = []
        // English headwords first for display (no stress marks), then Korean–English, then Korean.
        let order = dictionaries.sorted { ($0 == .english ? 0 : 1) < ($1 == .english ? 0 : 1) }
        for dict in order {
            for r in backend.records(for: query, in: dict, method: .prefix, limit: prefixLimit, includeBodies: false) {
                let display = TextNormalization.displayHeadword(r.entryHeadword, dictionary: dict)
                let k = TextNormalization.foldedKey(display)
                guard k.hasPrefix(q), k != q, !seen.contains(k) else { continue }
                seen.insert(k)
                words.append(display)
            }
        }
        return Array(words.sorted { TextNormalization.foldedKey($0) < TextNormalization.foldedKey($1) }.prefix(limit))
    }

    // MARK: Korean fallback

    /// The dictionary forms the Korean dictionary lists for `query`, from the first ending reading
    /// that finds a real entry, merged with the other candidates of that reading (들었다 → 들다
    /// and 듣다). Accepts derived sub-entries (공부했다 → 공부하다, listed inside 공부). After a
    /// verb ending, noun homonyms are dropped (갔다 → 가다¹ 동사, not 가다² 명사). Cross-reference
    /// stubs (몰르다 “⇒ 마르다 (전라 방언)”) rank last, and a reading that finds only stubs gives way
    /// to a later one.
    struct KoreanForms {
        var first: KoreanInflection.Candidate
        var found: [(DictionaryID, [DictionaryRecord])]
        /// Record identity → the candidate that found it.
        var candidateFor: [String: KoreanInflection.Candidate]
    }

    /// Banner for a record found through the Korean fallback. When the dictionary form lives inside
    /// another headword's entry (공부하다 in 공부), the banner says so.
    static func koreanResolution(query: String, candidate: KoreanInflection.Candidate, record: DictionaryRecord) -> Resolution {
        let entry = TextNormalization.displayHeadword(record.entryHeadword, dictionary: record.dictionary)
        let inside = TextNormalization.foldedKey(entry) != TextNormalization.foldedKey(candidate.form)
        var r = Resolution(query: query, headword: inside ? candidate.form : entry, kind: .koreanDictionaryForm(candidate.reason), offersExactSearch: true)
        if inside { r.entry = entry }
        return r
    }

    /// An entry whose whole body is a pointer to another headword ("⇒ 흐르다 1", dialect forms).
    public static func isCrossReferenceStub(_ r: DictionaryRecord) -> Bool {
        let t = r.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        if t.count < 140, t.contains("⇒") { return true }
        if String(t.prefix(40)).contains("〈옛말〉") { return true } // archaic forms (느다 〈옛말〉 낫다²)
        return t.count < 100 && t.contains("방언")
    }

    static func isVerbal(_ r: DictionaryRecord) -> Bool {
        EntryMetadata.partsOfSpeech(html: r.html).contains { $0.contains("동사") || $0.contains("형용사") }
    }

    static func isNominal(_ r: DictionaryRecord) -> Bool {
        EntryMetadata.partsOfSpeech(html: r.html).contains { $0.contains("명사") || $0.contains("수사") }
    }

    /// The phrase and its looser forms a host entry may keep it under: "give something up" → "give up";
    /// "make up for" → "make up" (two words at least).
    static func phraseForms(_ phrase: String) -> [String] {
        var out = [phrase]
        let loose = PhraseFinder.normalize(phrase, dropPlaceholders: true)
        if loose.contains(" "), loose != PhraseFinder.normalize(phrase) { out.append(loose) }
        var words = loose.split(separator: " ").map(String.init)
        while words.count >= 3 { words.removeLast(); out.append(words.joined(separator: " ")) }
        return out
    }

    /// Whether `phrase` appears as whole words in `text` ("instead of" in "(instead of) as a substitute").
    static func phraseOccurs(_ phrase: String, in text: String) -> Bool {
        let p = TextNormalization.foldText(phrase).trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty else { return false }
        let pattern = "(?<![\\p{L}])" + NSRegularExpression.escapedPattern(for: p).replacingOccurrences(of: " ", with: "\\s+") + "(?![\\p{L}])"
        return TextNormalization.foldText(text).range(of: pattern, options: .regularExpression) != nil
    }

    func koreanDictionaryForm(_ query: String, dictionaries: [DictionaryID], verbReadingsOnly: Bool = false) -> KoreanForms? {
        var candidates = Array(KoreanInflection.candidates(for: query).prefix(40))
        if verbReadingsOnly { candidates = candidates.filter { $0.isVerbForm && $0.reason != "a stem" } }
        var fallback: KoreanForms?
        var index = 0
        while index < candidates.count {
            let group = candidates[index].group
            var members: [KoreanInflection.Candidate] = []
            while index < candidates.count, candidates[index].group == group { members.append(candidates[index]); index += 1 }
            // Fetch every reading of the group first, then rank them.
            var fetched: [(KoreanInflection.Candidate, [DictionaryID: [DictionaryRecord]])] = []
            for candidate in members {
                var perDict: [DictionaryID: [DictionaryRecord]] = [:]
                for dict in dictionaries {
                    var recs = dedupe(backend.records(for: candidate.form, in: dict, method: .exact, limit: exactLimit, includeBodies: true), query: candidate.form)
                        .filter { Self.tier(of: $0, query: candidate.form) != nil }
                    let own = { (r: DictionaryRecord) in TextNormalization.foldedKey(r.entryHeadword) == TextNormalization.foldedKey(candidate.form) }
                    if candidate.isVerbForm {
                        let verbal = recs.filter { !own($0) || Self.isVerbal($0) }
                        if !verbal.isEmpty { recs = verbal }
                    } else if !candidate.leads, members.contains(where: \.isVerbForm) {
                        // A noun reading beside a verb reading (먹을 → 먹 “ink”): nouns and pronouns only.
                        recs = recs.filter { !own($0) || Self.isNominal($0) }
                    }
                    // The dictionary form's own entry (감사하다 感謝-) beats entries that only list it as a
                    // derived word (감사 甘死 … 파생어 감사-하다): when one exists, the others go.
                    let ownReal = recs.filter { own($0) && !Self.isCrossReferenceStub($0) }
                    if !ownReal.isEmpty { recs = ownReal + recs.filter { own($0) && Self.isCrossReferenceStub($0) } }
                    perDict[dict] = recs
                }
                fetched.append((candidate, perDict))
            }
            // Leaders keep their place; the others go fullest entry first (쓰다 before 써다),
            // and a pronoun reading beats a verb reading (나는 → 나, 그는 → 그).
            func score(_ c: KoreanInflection.Candidate, _ recs: [DictionaryRecord]) -> Int {
                let real = recs.filter { !Self.isCrossReferenceStub($0) }
                if !c.isVerbForm, real.contains(where: { EntryMetadata.partsOfSpeech(html: $0.html).contains { $0.contains("대명사") } }) { return Int.max }
                return real.map(\.plainText.count).max() ?? 0
            }
            let scored = fetched.enumerated().map { (i, f) in (i, f, score(f.0, f.1.values.flatMap { $0 })) }
            let ordered = scored.sorted { x, y in
                if x.1.0.leads != y.1.0.leads { return x.1.0.leads }
                if x.1.0.leads { return x.0 < y.0 }
                return (x.2, -x.0) > (y.2, -y.0)
            }.map(\.1)
            var merged: [DictionaryID: [(DictionaryRecord, Int)]] = [:]
            var candidateFor: [String: KoreanInflection.Candidate] = [:]
            for (rank, (candidate, perDict)) in ordered.enumerated() {
                for dict in dictionaries {
                    var list = merged[dict] ?? []
                    for r in perDict[dict] ?? [] where candidateFor[Self.identity(r)] == nil {
                        candidateFor[Self.identity(r)] = candidate
                        list.append((r, rank))
                    }
                    merged[dict] = list
                }
            }
            let all = merged.values.flatMap { $0 }
            guard !all.isEmpty else { continue }
            if verbReadingsOnly, !all.contains(where: { Self.isVerbal($0.0) && !Self.isCrossReferenceStub($0.0) }) { continue }
            // Real entries first (in candidate order, then dictionary order), stubs last.
            var found: [(DictionaryID, [DictionaryRecord])] = []
            for dict in dictionaries {
                let list = (merged[dict] ?? []).enumerated().sorted { x, y in
                    let sx = Self.isCrossReferenceStub(x.element.0), sy = Self.isCrossReferenceStub(y.element.0)
                    if sx != sy { return !sx }
                    return (x.element.1, x.offset) < (y.element.1, y.offset)
                }.map(\.element.0)
                found.append((dict, list))
            }
            // Headwords that are only stubs (몰르다, 흘르다) go when a real entry was found.
            let real = Set(found.flatMap(\.1).filter { !Self.isCrossReferenceStub($0) }.map { Self.foldCaseKept($0.entryHeadword) })
            if !real.isEmpty {
                found = found.map { d, list in (d, list.filter { real.contains(Self.foldCaseKept($0.entryHeadword)) }) }
            }
            let firstRecord = found.flatMap(\.1).first!
            let forms = KoreanForms(first: candidateFor[Self.identity(firstRecord)]!, found: found, candidateFor: candidateFor)
            if !Self.isCrossReferenceStub(firstRecord) { return forms }
            if fallback == nil { fallback = forms }
        }
        return fallback
    }

    // MARK: No entry

    public func suggestions(for query: String, dictionaries: [DictionaryID], limit: Int = 3) -> (words: [String], stem: String?) {
        let q = TextNormalization.foldedKey(query)
        guard q.count >= 2 else { return ([], nil) }
        var scored: [(word: String, distance: Int, source: Int)] = []
        func consider(_ word: String, source: Int) {
            let k = TextNormalization.foldedKey(word)
            guard k != q, !scored.contains(where: { TextNormalization.foldedKey($0.word) == k }) else { return }
            scored.append((word, Self.editDistance(k, q), source))
        }
        // Spelling guesses that the dictionaries actually contain.
        if Routing.of(query) == .english {
            for guess in speller.guesses(for: query).prefix(8) {
                let exists = dictionaries.contains { dict in
                    backend.records(for: guess, in: dict, method: .exact, limit: 5, includeBodies: false)
                        .contains { TextNormalization.foldedKey($0.entryHeadword) == TextNormalization.foldedKey(guess) }
                }
                if exists { consider(guess, source: 0) }
            }
        }
        // Shorten the query until some headword starts with it.
        var stem: String?
        let chars = Array(query)
        let minLength = max(2, chars.count - 5)
        if chars.count - 1 >= minLength {
            for length in stride(from: chars.count - 1, through: minLength, by: -1) {
                let prefix = String(chars.prefix(length))
                let hits = startsWith(prefix, dictionaries: dictionaries, limit: 40)
                if !hits.isEmpty {
                    stem = prefix
                    for h in hits { consider(h, source: 1) }
                    break
                }
            }
        }
        let maxDistance = max(2, q.count / 2)
        var ranked = scored.filter { $0.distance <= maxDistance }
            .sorted { ($0.distance, $0.source) < ($1.distance, $1.source) }
        var cap = limit
        if let top = ranked.first, top.distance <= 1 {
            // A clear best match (serendipty → serendipity): keep its closest relatives only
            // (serendipitous), not every far word that shares the stem (serendipper).
            let topKey = TextNormalization.foldedKey(top.word)
            func shared(_ w: String) -> Int { zip(topKey, TextNormalization.foldedKey(w)).prefix { $0 == $1 }.count }
            let rest = ranked.dropFirst()
            if rest.allSatisfy({ $0.distance >= top.distance + 2 }) {
                cap = min(limit, 2)
                ranked = [top] + rest.sorted { (shared($0.word), -$0.distance) > (shared($1.word), -$1.distance) }
            }
        }
        let words = ranked.prefix(cap).map(\.word)
        return (Array(words), stem)
    }

    /// Optimal-string-alignment edit distance (transpositions count as one edit).
    public static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
                }
            }
        }
        return d[a.count][b.count]
    }
}
