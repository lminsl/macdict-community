import Foundation

/// Got it / Not yet. Neither is a grade: Not yet just means "come back to it".
public enum StudyResult: String, Sendable, Hashable, Codable {
    case gotIt = "got"
    case notYet = "notyet"
}

/// A sense the owner marked studied (a reference only: dictionary id + headword + homonym + sense anchor),
/// with its Self-test results as counts. The definition itself is never stored; Self-test reads it live
/// from the open entry.
public struct StudyMark: Sendable, Hashable, Identifiable {
    public var id: Int64
    public var ref: SenseRef
    public var markedAt: Date
    public var lastResult: StudyResult?
    public var lastTested: Date?
    public var gotCount: Int
    public var notYetCount: Int

    public init(id: Int64 = 0, ref: SenseRef, markedAt: Date = Date(), lastResult: StudyResult? = nil, lastTested: Date? = nil,
                gotCount: Int = 0, notYetCount: Int = 0) {
        self.id = id; self.ref = ref; self.markedAt = markedAt; self.lastResult = lastResult; self.lastTested = lastTested
        self.gotCount = gotCount; self.notYetCount = notYetCount
    }

    /// The ring drawn round the sense's dot.
    public var ring: StudyRing {
        switch lastResult {
        case .gotIt: .gotIt
        case .notYet: .practising
        case nil: .marked
        }
    }

    /// Sort key: part-of-speech section, then sense number.
    var order: Int { ref.parts.map { $0.pos * 1000 + $0.sense } ?? Int.max }
}

/// What the dot says. Green ring = got it. A sense still being practised gets a soft neutral ring
/// (never red: a "not yet" is not a failure). A sense marked but not tested yet has no ring.
public enum StudyRing: String, Sendable, Hashable {
    case marked = "none"
    case practising = "practising"
    case gotIt = "got"
}

/// One run through the marked senses of the open entry. Pure state; the page model drives it.
public struct SelfTestSession: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        /// Sense anchor ("p1.s2").
        public var anchor: String
        public var revealed = false
        public var result: StudyResult?
        public init(anchor: String) { self.anchor = anchor }
    }

    /// Which entry the session belongs to ("dict|headword|homonym").
    public var entryKey: String
    public private(set) var items: [Item]
    /// Index of the sense being recalled now; == items.count when the run is done.
    public private(set) var current: Int = 0

    public init(entryKey: String, anchors: [String]) {
        self.entryKey = entryKey
        var seen = Set<String>()
        self.items = anchors.filter { seen.insert($0).inserted }.map(Item.init(anchor:))
    }

    public var isDone: Bool { current >= items.count }
    public var currentItem: Item? { isDone ? nil : items[current] }
    public var gotCount: Int { items.filter { $0.result == .gotIt }.count }
    public var notYetCount: Int { items.filter { $0.result == .notYet }.count }

    /// "2 of 2": the position of the sense being recalled (or the last one, when done).
    public var position: String {
        guard !items.isEmpty else { return "" }
        return "\(min(current + 1, items.count)) of \(items.count)"
    }

    /// Whether a sense's definition is covered in the entry right now: every marked sense not yet revealed.
    public func isCovered(_ anchor: String) -> Bool {
        guard let i = items.firstIndex(where: { $0.anchor == anchor }) else { return false }
        return !items[i].revealed
    }

    public mutating func reveal() {
        guard !isDone else { return }
        items[current].revealed = true
    }

    /// Reveal a given sense (clicking its cover in the entry). It becomes the current one if it is still to come.
    public mutating func reveal(anchor: String) {
        guard let i = items.firstIndex(where: { $0.anchor == anchor }), items[i].result == nil else { return }
        if i != current, !isDone {
            // Bring it forward, keeping the others in order. The one it displaces goes back under its cover, so
            // when its turn comes there is still something to recall.
            if items[current].result == nil { items[current].revealed = false }
            let item = items.remove(at: i)
            items.insert(item, at: current)
        } else if isDone {
            return
        }
        items[current].revealed = true
    }

    /// Records the answer for the current sense (only after it was revealed) and moves on. Returns its anchor.
    @discardableResult
    public mutating func answer(_ result: StudyResult) -> String? {
        guard !isDone, items[current].revealed else { return nil }
        items[current].result = result
        let anchor = items[current].anchor
        current += 1
        return anchor
    }

    /// Senses marked while the run is open join it at the end (a finished run goes on to them).
    public mutating func add(anchors: [String]) {
        for a in anchors where !items.contains(where: { $0.anchor == a }) { items.append(Item(anchor: a)) }
    }

    /// Senses unmarked while the run is open leave it (answered ones stay in the tally).
    public mutating func remove(anchor: String) {
        guard let i = items.firstIndex(where: { $0.anchor == anchor }), items[i].result == nil else { return }
        items.remove(at: i)
    }

    /// A new run over the same senses ("Test again"), or only those still Not yet.
    /// `marked` (when given) is what is still marked studied: a sense unmarked during the run doesn't come back.
    public func restarted(onlyNotYet: Bool = false, marked: [String]? = nil) -> SelfTestSession {
        let keep = { (a: String) in marked.map { $0.contains(a) } ?? true }
        let all = items.map(\.anchor).filter(keep)
        let anchors = onlyNotYet ? items.filter { $0.result == .notYet }.map(\.anchor).filter(keep) : all
        return SelfTestSession(entryKey: entryKey, anchors: anchors.isEmpty ? all : anchors)
    }

    /// Drops senses that are no longer marked and have no answer in this run (used when a kept run is resumed).
    public mutating func keepOnly(marked: [String]) {
        let set = Set(marked)
        let cur = currentItem?.anchor
        items.removeAll { !set.contains($0.anchor) && $0.result == nil }
        if let cur, let i = items.firstIndex(where: { $0.anchor == cur }) { current = i }
        else { current = items.firstIndex(where: { $0.result == nil }) ?? items.count }
    }
}

/// Words Self-test shows. Positive reinforcement: wins are celebrated, a Not yet is neutral,
/// and no line ever shows a zero, a score of misses, or words of failure.
public enum SelfTestCopy {
    /// "What does fault mean here? Say it to yourself, then reveal."
    public static func question(headword: String) -> String {
        "What does \(headword) mean here? Say it to yourself, then reveal."
    }

    /// Summary at the end of a run.
    public static func summary(got: Int, notYet: Int) -> String {
        switch (got, notYet) {
        case (_, 0) where got > 0:
            return got == 1 ? "Got it. Nicely done." : "All \(got) got. Nicely done."
        case (0, _) where notYet > 0:
            return notYet == 1 ? "One to come back to. Each look makes the next easier." : "\(notYet) to come back to. Each look makes the next easier."
        case _ where got > 0 && notYet > 0:
            return "\(got) got it · \(notYet) to come back to."
        default:
            return "Mark senses studied, then test yourself here."
        }
    }

    /// Toast after marking: "Marked noun 2 studied." / "Marked verb 1–14 studied (14 senses)."
    public static func marked(labels: [String], added: Int, rangeLabel: String? = nil) -> String {
        if added == 0 {
            return labels.count == 1 ? "\(labels[0]) is already studied. Test it in Self-test." : "Those senses are already studied. Test them in Self-test."
        }
        if let rangeLabel { return "Marked \(rangeLabel) studied (\(labels.count == 1 ? "1 sense" : "\(labels.count) senses")). Self-test covers them." }
        if labels.count == 1 { return "Marked \(labels[0]) studied. Self-test covers it." }
        return "Marked \(labels.joined(separator: ", ")) studied. Self-test covers them."
    }

    /// The line under a sense in the list: "✓ Got it", "Not yet · next time", or how often it was got before.
    public static func history(gotCount: Int, notYetCount: Int) -> String {
        if gotCount == 0 && notYetCount == 0 { return "Not tested yet" }
        if gotCount == 0 { return "Practising" }
        return gotCount == 1 ? "Got it once" : "Got it \(gotCount) times"
    }
}

/// "Mark verb 1–14 studied": a part-of-speech section and a range of sense numbers.
public struct StudyRange: Sendable, Equatable {
    /// Part-of-speech section (1-based, as in the sense anchors "p2.s3"); nil = the only (or first) section.
    public var pos: Int?
    public var from: Int
    public var to: Int
    /// The section's word as the owner typed or as the entry labels it ("verb").
    public var posWord: String
    /// The range counts the section's numbered senses ("1." "2.") and takes every circled sense under them
    /// (Korean dictionary entries with both tiers: sense numbers there are SenseRef.composite numbers).
    public var byMajor: Bool

    public init(pos: Int?, from: Int, to: Int, posWord: String = "", byMajor: Bool = false) {
        self.pos = pos; self.from = min(from, to); self.to = max(from, to); self.posWord = posWord; self.byMajor = byMajor
    }

    /// "verb 1–14", "sense 3", "noun 2".
    public var label: String {
        let head = posWord.isEmpty ? "sense" : posWord
        return from == to ? "\(head) \(from)" : "\(head) \(from)–\(to)"
    }

    /// One section of the open entry: its anchor number, its label as the dictionary prints it, and its sense numbers.
    public struct Section: Sendable, Equatable {
        public var pos: Int
        public var label: String
        public var senses: [Int]
        /// The word that names this section uniquely in its entry ("verb"; "transitive verb" / "intransitive verb"
        /// when a Korean–English entry has both 타동사 and 자동사). Set by `StudyRange.named(_:)`.
        public var word: String
        public init(pos: Int, label: String, senses: [Int], word: String = "") {
            self.pos = pos; self.label = label; self.senses = senses; self.word = word
        }
        /// "verb" for "동사, 타동사", "noun" for "명사"/"noun", "adjective" for "adj.".
        public var englishWord: String { StudyRange.englishPOS(label) }
        /// The section's own word, or "" when it has no part of speech.
        public var name: String { word.isEmpty ? englishWord : word }
        /// Senses numbered "1. ①" (composite numbers): a range counts the "1." level.
        public var byMajor: Bool { senses.contains { $0 >= SenseRef.compositeBase } }
        /// The numbers a range is typed in: the sense numbers, or the "1." level when there are two tiers.
        public var rangeNumbers: [Int] {
            byMajor ? Array(Set(senses.map(StudyRange.major))).sorted() : senses.sorted()
        }
    }

    /// Gives each section a unique word: the English part of speech, or for a second section with the same
    /// one, a word that tells them apart (타동사 → "transitive verb", 자동사 → "intransitive verb").
    public static func named(_ sections: [Section]) -> [Section] {
        var counts: [String: Int] = [:]
        for s in sections { counts[s.englishWord, default: 0] += 1 }
        var used: [String: Int] = [:]
        return sections.map { s in
            var s = s
            let e = s.englishWord
            if e.isEmpty || counts[e, default: 0] < 2 { s.word = e; return s }
            let l = s.label.trimmingCharacters(in: .whitespaces)
            var w: String
            // "타동사", or "동사, 타동사" when the entry heads its verb sections with both labels.
            if l.contains("타동사") || l.lowercased().hasPrefix("transitive") { w = "transitive \(e)" }
            else if l.contains("자동사") || l.lowercased().hasPrefix("intransitive") { w = "intransitive \(e)" }
            else { w = e }
            used[w, default: 0] += 1
            if used[w]! > 1 { w += " \(used[w]!)" }
            s.word = w
            return s
        }
    }

    /// Reads "verb 1-14", "v 1–14", "noun 2", "1-3", "동사 1~3", "자동사 1-3", "vi 2", "verb 1 to 14", "①-③"
    /// against the entry's sections. Returns nil when the text names no range the entry has.
    public static func parse(_ text: String, sections rawSections: [Section]) -> StudyRange? {
        let sections = rawSections.contains { !$0.word.isEmpty } ? rawSections : named(rawSections)
        var t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        t = String(t.map { c -> String in
            let n = SenseRef.circledValue(c)
            return n > 0 ? " \(n)" : String(c)
        }.joined())
        t = t.replacingOccurrences(of: #"^mark\s+"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+studied$"#, with: "", options: .regularExpression)
        t = t.trimmingCharacters(in: .whitespaces)
        let pattern = #"^([^\d]*?)\s*(\d{1,3})(?:\s*(?:-|–|—|~|to|\.\.)\s*(\d{1,3}))?$"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: t).map { String(t[$0]) } }
        var word = (group(1) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " .,:")).replacingOccurrences(of: "senses", with: "")
            .replacingOccurrences(of: "sense", with: "").trimmingCharacters(in: .whitespaces)
        word = word.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard let a = group(2).flatMap(Int.init) else { return nil }
        let b = group(3).flatMap(Int.init) ?? a
        guard max(a, b) > 0, !sections.isEmpty else { return nil }
        let section: Section?
        if word.isEmpty {
            section = sections.first
        } else {
            let aliases = ["vt": "transitive verb", "v.t.": "transitive verb", "vi": "intransitive verb", "v.i.": "intransitive verb",
                           "tr": "transitive verb", "intr": "intransitive verb"]
            let w = aliases[word] ?? word
            let lw = { (s: Section) in s.name.lowercased() }
            let ll = { (s: Section) in s.label.lowercased().trimmingCharacters(in: .whitespaces) }
            // The section's own word or printed label first (so 자동사 is the 자동사 section, not the first verb one),
            // then a prefix of either, then the English part of speech.
            section = sections.first { lw($0) == w || ll($0) == w }
                ?? sections.first { lw($0).hasPrefix(w) || ll($0).hasPrefix(w) }
                ?? sections.first { $0.englishWord == englishPOS(w) && !englishPOS(w).isEmpty }
        }
        guard let section else { return nil }
        // A range past the section's ends is read up to them ("verb 0-999" on 3 verb senses → verb 1–3).
        let numbers = section.rangeNumbers
        guard let lo = numbers.first, let hi = numbers.last else { return nil }
        let from = max(min(a, b), lo), to = min(max(a, b), hi)
        guard from <= to else { return nil }
        let r = StudyRange(pos: section.pos, from: from, to: to, posWord: section.name.isEmpty ? section.label : section.name,
                           byMajor: section.byMajor)
        return r.select(in: [section]).isEmpty ? nil : r
    }

    /// The (pos, sense) pairs of the range that the entry has.
    public func select(in sections: [Section]) -> [(pos: Int, sense: Int)] {
        let section = pos.flatMap { p in sections.first { $0.pos == p } } ?? sections.first
        guard let section else { return [] }
        return section.senses.filter { n in
            let k = byMajor ? StudyRange.major(n) : n
            return k >= from && k <= to
        }.map { (section.pos, $0) }
    }

    /// The "1." level of a sense number (103 → 1; a one-tier 2 → 2).
    public static func major(_ n: Int) -> Int { n >= SenseRef.compositeBase ? n / SenseRef.compositeBase : n }

    /// The part-of-speech word in English for a label from any of the three dictionaries.
    public static func englishPOS(_ label: String) -> String {
        let l = label.lowercased().trimmingCharacters(in: .whitespaces)
        let table: [(String, String)] = [
            ("adverb", "adverb"), ("adv", "adverb"), ("adjective", "adjective"), ("adj", "adjective"), ("a.", "adjective"),
            ("noun", "noun"), ("n.", "noun"), ("n", "noun"), ("verb", "verb"), ("v.", "verb"), ("v", "verb"),
            ("preposition", "preposition"), ("prep", "preposition"), ("conjunction", "conjunction"), ("pronoun", "pronoun"),
            ("exclamation", "exclamation"), ("abbreviation", "abbreviation"),
            ("부사", "adverb"), ("형용사", "adjective"), ("대명사", "pronoun"), ("명사", "noun"), ("의존 명사", "noun"),
            ("타동사", "verb"), ("자동사", "verb"), ("보조 동사", "verb"), ("동사", "verb"), ("전치사", "preposition"),
            ("접속사", "conjunction"), ("감탄사", "exclamation"),
        ]
        // Exact word first ("n" must not swallow "noun" typed in full), then prefixes.
        if let hit = table.first(where: { l == $0.0 }) { return hit.1 }
        return table.first { l.hasPrefix($0.0) && $0.0.count > 1 }?.1 ?? ""
    }
}

extension AIReference {
    /// What "Ask AI for a harder one" sends: the word, its part of speech and the sense number only (never the
    /// entry's text, never the definition). Exposed for tests.
    public static func harderQuestionPrompt(word: String, partOfSpeech: String, sense: Int) -> String {
        var s = "Word: \(word)\n"
        if !partOfSpeech.isEmpty { s += "Part of speech: \(partOfSpeech)\n" }
        if sense > 0 { s += "Sense number in the learner's dictionary: \(sense)\n" }
        return s + "Write one harder self-test question about this word."
    }

    /// One harder recall question, asked only when the owner presses "Ask AI for a harder one".
    public func harderQuestion(word: String, partOfSpeech: String, sense: Int) async throws -> String {
        try await harderAnswer(word: word, partOfSpeech: partOfSpeech, sense: sense).text
    }

    /// The same, with who answered.
    public func harderAnswer(word: String, partOfSpeech: String, sense: Int) async throws -> AIAnswer {
        let system = """
        You write one short self-test question for an advanced English learner whose first language is Korean, who has just \
        recalled a sense of a word from their dictionary. Ask one harder question (a use in a new sentence, a near-synonym to tell \
        apart, or a collocation), in at most 40 words. Do not give the answer or a definition.
        """
        return try await answer(system: system, user: Self.harderQuestionPrompt(word: word, partOfSpeech: partOfSpeech, sense: sense),
                                maxTokens: 1024, purpose: .harder)
    }
}
