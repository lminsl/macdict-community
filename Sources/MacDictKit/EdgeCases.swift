import Foundation

// M4 · Edge cases: long-entry outline and progress, odd selections, calm status messages.

/// The outline of a very long entry (set, take, run): its parts of speech with their sense ranges, then its
/// phrase blocks, plus studied progress. Built from the senses read live from the entry; nothing is stored.
public struct EntryOutline: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public enum Target: Sendable, Equatable { case section(pos: Int), block(index: Int) }
        public var name: String
        /// "1–28" for a part of speech, "24" for a phrase block.
        public var detail: String
        public var target: Target
        public var id: String { "\(name)|\(detail)" }
    }

    public var rows: [Row]
    /// Numbered senses (parts of speech only; phrases are counted in their own rows).
    public var senseCount: Int

    /// Entries at least this long get the outline, the "sense N of M" marker and the progress bar.
    public static let longThreshold = 20

    public static func isLong(senseCount: Int) -> Bool { senseCount >= longThreshold }

    public init(sections: [StudyRange.Section], blocks: [(title: String, count: Int)]) {
        var rows: [Row] = []
        for s in sections {
            let nums = s.rangeNumbers
            guard let lo = nums.first, let hi = nums.last else { continue }
            rows.append(Row(name: s.name.isEmpty ? "senses" : s.name, detail: lo == hi ? "\(lo)" : "\(lo)–\(hi)", target: .section(pos: s.pos)))
        }
        // One row per kind of block (an entry can split its phrases over several blocks); it jumps to the first.
        var seen: [String: Int] = [:]
        var blockRows: [Row] = []
        for (i, b) in blocks.enumerated() where b.count > 0 {
            if let k = seen[b.title] {
                let n = (Int(blockRows[k].detail) ?? 0) + b.count
                blockRows[k].detail = "\(n)"
            } else {
                seen[b.title] = blockRows.count
                blockRows.append(Row(name: b.title.lowercased(), detail: "\(b.count)", target: .block(index: i)))
            }
        }
        rows += blockRows
        self.rows = rows
        self.senseCount = sections.reduce(0) { $0 + $1.senses.count }
    }

    /// "14 of 74 studied. Nice pace." Positive at every count; nothing is said as a zero.
    public static func progressText(studied: Int, total: Int) -> String {
        guard total > 0 else { return "" }
        if studied <= 0 { return "\(total) senses. Mark them studied as you go." }
        if studied >= total { return "All \(total) studied. Lovely work." }
        return "\(studied) of \(total) studied. Nice pace."
    }

    /// Fraction for the bar (nil = no bar: nothing studied yet is not shown as an empty bar).
    public static func progressFraction(studied: Int, total: Int) -> Double? {
        guard total > 0, studied > 0 else { return nil }
        return min(1, Double(studied) / Double(total))
    }

    /// Where to pick up: the first unmarked sense after the last marked one (entry order). Nil without marks
    /// or when everything after them is marked.
    public static func resumeAnchor(order: [String], marked: Set<String>) -> String? {
        guard let last = order.lastIndex(where: { marked.contains($0) }) else { return nil }
        return order[(last + 1)...].first { !marked.contains($0) }
    }

    /// "verb · sense 14 of 28" for the sense at the top of the view.
    public static func marker(sectionName: String, number: Int, printed: String, of count: Int) -> String {
        let head = sectionName.isEmpty ? "sense" : "\(sectionName) · sense"
        return "\(head) \(printed.isEmpty ? String(number) : printed) of \(count)"
    }
}

extension StudyRange {
    /// "Mark verb 1–14 studied" while reading sense 14: from the first unmarked sense of that section up to the
    /// current one. Nil when they are all marked already (or the section counts two tiers).
    public static func upTo(current: Int, in section: Section, marked: Set<Int>) -> StudyRange? {
        guard !section.byMajor else { return nil }
        let nums = section.senses.sorted().filter { $0 <= current }
        guard let from = nums.first(where: { !marked.contains($0) }) else { return nil }
        return StudyRange(pos: section.pos, from: from, to: current, posWord: section.name)
    }

    /// The Mark a range placeholder: the next senses not yet marked ("transitive verb 15–16"), else the entry's
    /// first two.
    public static func suggestion(sections: [Section], marked: Set<String>) -> String {
        for s in sections {
            let nums = s.rangeNumbers
            let unmarked = nums.filter { n in
                if s.byMajor { return !s.senses.filter { StudyRange.major($0) == n }.allSatisfy { marked.contains(SenseRef.anchor(pos: s.pos, sense: $0)) } }
                return !marked.contains(SenseRef.anchor(pos: s.pos, sense: n))
            }
            guard let lo = unmarked.first else { continue }
            var hi = lo
            if let next = nums.first(where: { $0 > lo }), unmarked.contains(next) { hi = next }
            let w = s.name.isEmpty ? "sense" : s.name
            return lo == hi ? "\(w) \(lo)" : "\(w) \(lo)–\(hi)"
        }
        guard let s = sections.first, let lo = s.rangeNumbers.first else { return "sense 1" }
        let hi = s.rangeNumbers.prefix(2).last ?? lo
        let w = s.name.isEmpty ? "sense" : s.name
        return lo == hi ? "\(w) \(lo)" : "\(w) \(lo)–\(hi)"
    }
}

/// What the selection bar offers depends on what was selected.
public enum SelectionMode: Sendable, Equatable {
    /// One word: Look up first.
    case word
    /// A span inside one sense (or outside any): the usual bar.
    case span
    /// A span across n senses: each action works per sense.
    case acrossSenses(Int)
    /// Several words of an example sentence: "Card with this example".
    case example

    public static func of(text: String, senseCount: Int, inExample: Bool) -> SelectionMode {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if senseCount >= 2 { return .acrossSenses(senseCount) }
        if let q = TextNormalization.lookupQuery(fromSelection: t), !q.contains(" ") { return .word }
        if inExample { return .example }
        return .span
    }

    /// "Note on both" / "Note on all 3".
    public static func noteLabel(_ n: Int) -> String { n == 2 ? "Note on both" : "Note on all \(n)" }
    public static func cardsLabel(_ n: Int) -> String { "\(n) cards" }
    public static func markLabel(_ n: Int) -> String { n == 2 ? "Mark both studied" : "Mark all \(n) studied" }
}

/// Calm, specific status lines (design/edge/Offline): what is off, what still works. Never red.
public enum StatusCopy {
    public static let offlineLead = "Offline."
    public static let offlineBody = "Web search and AI reference wait for internet. The dictionary, notes and self-test all work."

    public static func ankiLead(ankiRunning: Bool) -> String {
        ankiRunning ? "Anki is open, but AnkiConnect isn't answering." : "Anki isn't open."
    }

    public static func ankiBody(waiting n: Int, ankiRunning: Bool) -> String {
        let cards = n == 1 ? "1 card is" : "\(n) cards are"
        return ankiRunning
            ? "\(cards) waiting and will send once it is (Anki ▸ Tools ▸ Add-ons ▸ Get Add-ons, code 2055492159)."
            : "\(cards) waiting and will send the next time it is."
    }

    /// "Korean dictionary is turned off on this Mac."
    public static func dictionaryOffLead(_ d: DictionaryID) -> String {
        switch d {
        case .korean: "Korean dictionary is turned off on this Mac."
        case .koreanEnglish: "Korean–English dictionary is turned off on this Mac."
        case .english: "English dictionary (New Oxford American) is turned off on this Mac."
        }
    }

    public static let dictionaryOffBody = "Turn it on in Dictionary › Settings."

    public static let staleDotsLead = "Difficulty dots are out of date"
    public static let staleDotsBody = "for this entry (the dictionary was updated). They're hidden until refreshed."

    public static let staleDotsOffline = "Refresh comes back with the internet."

    public static let webSearchWaiting = "Offline. The web search opens when you're back online."
}
