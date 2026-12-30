import Foundation

// History: every word the owner looked up, across days. References and the owner's own actions only: the headword, the
// dictionary, the homonym number, when, how many times and how it was reached. Never entry text, and never the system log.

/// How a lookup began.
public enum HistoryVia: String, CaseIterable, Sendable {
    /// Typed in the search field.
    case typed
    /// Look up on a selection (recursive lookup), or a word in the rail ("Also a form of", "See also").
    case lookUp = "look-up"
    /// A cross-reference link inside an entry.
    case link
    /// Services ▸ Look Up in MacDict.
    case service
    /// A macdict-community:// link (or the --lookup launch argument).
    case url
    /// Opened from the History panel itself.
    case history

    public var label: String {
        switch self {
        case .typed: "typed"
        case .lookUp: "Look up"
        case .link: "link"
        case .service: "Services"
        case .url: "macdict-community://"
        case .history: "History"
        }
    }
}

/// One lookup, as the recorder receives it.
public struct HistoryVisit: Sendable, Equatable {
    public var dictionary: DictionaryID
    public var headword: String
    public var homonym: Int
    public var via: HistoryVia
    public var at: Date
    public init(dictionary: DictionaryID, headword: String, homonym: Int = 0, via: HistoryVia, at: Date = Date()) {
        self.dictionary = dictionary; self.headword = headword; self.homonym = homonym; self.via = via; self.at = at
    }
}

/// One row of the history: a word on a day (the same word looked up again that day is the same row, counted).
public struct HistoryEntry: Sendable, Equatable, Identifiable {
    public var id: Int64
    /// Local calendar day, "2026-11-11".
    public var day: String
    public var dictionary: DictionaryID
    public var headword: String
    /// `TextNormalization.foldedKey(headword)`.
    public var key: String
    public var homonym: Int
    public var firstAt: Date
    public var lastAt: Date
    public var count: Int
    public var firstVia: HistoryVia
    public var lastVia: HistoryVia

    /// Korean headwords and the Korean dictionary.
    public var isKorean: Bool { dictionary == .korean || TextNormalization.containsHangul(headword) }
    /// "bear¹" for the first homonym, "bear" when the word has one entry.
    public var displayHeadword: String { homonym > 0 ? headword + Self.superscript(homonym) : headword }

    static func superscript(_ n: Int) -> String {
        let map: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
        return String(String(n).map { map[$0] ?? $0 })
    }
}

/// A cleared batch kept in the backup table.
public struct HistoryBackupBatch: Sendable, Equatable {
    public var clearedAt: Date
    public var rows: Int
}

extension PageStore {
    /// History tables: `history` (one row per word per day) and `history_backup` (what Clear history… moved; never deleted).
    func migrateHistory() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            day TEXT NOT NULL, dict_id TEXT NOT NULL, headword TEXT NOT NULL, hkey TEXT NOT NULL, homonym INTEGER NOT NULL DEFAULT 0,
            first_at REAL NOT NULL, last_at REAL NOT NULL, count INTEGER NOT NULL DEFAULT 1,
            first_via TEXT NOT NULL, last_via TEXT NOT NULL,
            UNIQUE(day, dict_id, hkey, homonym));
        CREATE INDEX IF NOT EXISTS history_last ON history(last_at);
        CREATE INDEX IF NOT EXISTS history_key ON history(hkey);
        CREATE TABLE IF NOT EXISTS history_backup (
            id INTEGER PRIMARY KEY AUTOINCREMENT, cleared_at REAL NOT NULL, restored_at REAL,
            day TEXT NOT NULL, dict_id TEXT NOT NULL, headword TEXT NOT NULL, hkey TEXT NOT NULL, homonym INTEGER NOT NULL DEFAULT 0,
            first_at REAL NOT NULL, last_at REAL NOT NULL, count INTEGER NOT NULL DEFAULT 1,
            first_via TEXT NOT NULL, last_via TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS history_backup_batch ON history_backup(cleared_at);
        """)
    }

    /// The local calendar day of a moment, "yyyy-MM-dd".
    public static func historyDay(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    private static let upsert = """
    INSERT INTO history (day, dict_id, headword, hkey, homonym, first_at, last_at, count, first_via, last_via)
    VALUES (?,?,?,?,?,?,?,1,?,?)
    ON CONFLICT(day, dict_id, hkey, homonym) DO UPDATE SET
        count = count + 1, first_at = min(first_at, excluded.first_at), last_at = max(last_at, excluded.last_at), last_via = excluded.last_via, headword = excluded.headword
    """

    /// Records one lookup. The same word (dictionary, homonym) on the same day is one row whose count goes up.
    public func recordHistory(_ v: HistoryVisit, calendar: Calendar = .current) throws {
        try recordHistory([v], calendar: calendar)
    }

    /// Many lookups in one transaction (an import, a test).
    public func recordHistory(_ visits: [HistoryVisit], calendar: Calendar = .current) throws {
        let usable = visits.filter { !$0.headword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !usable.isEmpty else { return }
        for v in usable { try check(v.headword) }
        try begin()
        do {
            for v in usable {
                let at = v.at.timeIntervalSince1970
                try run(Self.upsert, [Self.historyDay(v.at, calendar: calendar), v.dictionary.rawValue, v.headword,
                                      TextNormalization.foldedKey(v.headword), v.homonym, at, at, v.via.rawValue, v.via.rawValue])
            }
            try commit()
        } catch {
            rollback()
            throw error
        }
    }

    private static let historyColumns = "id, day, dict_id, headword, hkey, homonym, first_at, last_at, count, first_via, last_via"

    private static func entry(_ r: Row) -> HistoryEntry {
        HistoryEntry(id: r.int(0), day: r.text(1), dictionary: DictionaryID(rawValue: r.text(2)) ?? .english, headword: r.text(3), key: r.text(4),
                     homonym: Int(r.int(5)), firstAt: Date(timeIntervalSince1970: r.double(6)), lastAt: Date(timeIntervalSince1970: r.double(7)),
                     count: Int(r.int(8)), firstVia: HistoryVia(rawValue: r.text(9)) ?? .typed, lastVia: HistoryVia(rawValue: r.text(10)) ?? .typed)
    }

    /// The history, newest first.
    public func history(limit: Int = 100_000) throws -> [HistoryEntry] {
        try query("SELECT \(Self.historyColumns) FROM history ORDER BY last_at DESC, id DESC LIMIT ?", [limit]) { Self.entry($0) }
    }

    /// One entry per normalized headword across dictionaries and homonyms.
    /// Use the same local day and most recent spelling as History, without its panel limit.
    public func vocabulary(on date: Date, calendar: Calendar = .current) throws -> [HistoryEntry] {
        let rows = try query("SELECT \(Self.historyColumns) FROM history WHERE day = ? ORDER BY last_at DESC, id DESC",
                             [Self.historyDay(date, calendar: calendar)]) { Self.entry($0) }
        var seen = Set<String>()
        return rows.filter { seen.insert($0.key).inserted }
    }

    public func historyCount() throws -> Int {
        try query("SELECT COUNT(*) FROM history", []) { Int($0.int(0)) }.first ?? 0
    }

    /// Total times a word was looked up across all days (folded headword).
    public func historyLookupCount(forKey key: String) throws -> Int {
        try query("SELECT COALESCE(SUM(count),0) FROM history WHERE hkey=?", [key]) { Int($0.int(0)) }.first ?? 0
    }

    /// Clear history…: moves every row to `history_backup` (with the moment it was cleared), then empties `history`, in one transaction.
    /// Nothing is deleted without its backup. Returns how many rows moved.
    @discardableResult
    public func clearHistory(at date: Date = Date()) throws -> Int {
        let n = try historyCount()
        guard n > 0 else { return 0 }
        try begin()
        do {
            try run("""
            INSERT INTO history_backup (cleared_at, day, dict_id, headword, hkey, homonym, first_at, last_at, count, first_via, last_via)
            SELECT ?, day, dict_id, headword, hkey, homonym, first_at, last_at, count, first_via, last_via FROM history
            """, [date.timeIntervalSince1970])
            try run("DELETE FROM history", [])
            try commit()
        } catch {
            rollback()
            throw error
        }
        return n
    }

    /// Cleared batches that have not been restored, newest first.
    public func historyBackups() throws -> [HistoryBackupBatch] {
        try query("SELECT cleared_at, COUNT(*) FROM history_backup WHERE restored_at IS NULL GROUP BY cleared_at ORDER BY cleared_at DESC", []) {
            HistoryBackupBatch(clearedAt: Date(timeIntervalSince1970: $0.double(0)), rows: Int($0.int(1)))
        }
    }

    /// Puts a cleared batch back (merging with anything recorded since) and marks it restored; the backup rows stay.
    @discardableResult
    public func restoreHistory(clearedAt: Date, at now: Date = Date()) throws -> Int {
        let t = clearedAt.timeIntervalSince1970
        let rows = try query("SELECT COUNT(*) FROM history_backup WHERE cleared_at=? AND restored_at IS NULL", [t]) { Int($0.int(0)) }.first ?? 0
        guard rows > 0 else { return 0 }
        try begin()
        do {
            try run("""
            INSERT INTO history (day, dict_id, headword, hkey, homonym, first_at, last_at, count, first_via, last_via)
            SELECT day, dict_id, headword, hkey, homonym, first_at, last_at, count, first_via, last_via FROM history_backup
            WHERE cleared_at=? AND restored_at IS NULL
            ON CONFLICT(day, dict_id, hkey, homonym) DO UPDATE SET
                count = count + excluded.count, first_at = min(first_at, excluded.first_at), last_at = max(last_at, excluded.last_at)
            """, [t])
            try run("UPDATE history_backup SET restored_at=? WHERE cleared_at=? AND restored_at IS NULL", [now.timeIntervalSince1970, t])
            try commit()
        } catch {
            rollback()
            throw error
        }
        return rows
    }

    /// Folded headwords that have a note / a card / a studied sense: the badges of the History rows, in one small query each.
    public func historyBadgeSets() throws -> (notes: Set<String>, cards: Set<String>, studied: Set<String>) {
        func keys(_ table: String) throws -> Set<String> {
            Set(try query("SELECT DISTINCT headword FROM \(table)", []) { TextNormalization.foldedKey($0.text(0)) })
        }
        return (try keys("notes"), try keys("cards"), try keys("studied"))
    }
}

/// Records lookups into the store unless history is paused. The only thing it ever sees is the reference to an entry.
public final class HistoryRecorder: @unchecked Sendable {
    public let store: PageStore?
    public let isPaused: @Sendable () -> Bool
    public let now: @Sendable () -> Date
    public let calendar: Calendar

    public init(store: PageStore?, isPaused: @escaping @Sendable () -> Bool = { false }, now: @escaping @Sendable () -> Date = { Date() },
                calendar: Calendar = .current) {
        self.store = store; self.isPaused = isPaused; self.now = now; self.calendar = calendar
    }

    /// Longest headword kept (the lookup limit is 80; a phrase page may be a little longer).
    public static let maxHeadwordLength = 120

    /// Returns true when a row was written or counted.
    @discardableResult
    public func record(dictionary: DictionaryID, headword: String, homonym: Int = 0, via: HistoryVia) -> Bool {
        let word = headword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let store, !isPaused(), !word.isEmpty, word.count <= Self.maxHeadwordLength else { return false }
        return (try? store.recordHistory(HistoryVisit(dictionary: dictionary, headword: word, homonym: homonym, via: via, at: now()), calendar: calendar)) != nil
    }
}

// MARK: Lists: filters, search, days

public enum HistoryFilter: String, CaseIterable, Sendable {
    case all, english, korean, withNotesOrCards, notRefinedYet

    public var label: String {
        switch self {
        case .all: "All"
        case .english: "English"
        case .korean: "Korean"
        case .withNotesOrCards: "Notes or cards"
        case .notRefinedYet: "Not refined yet"
        }
    }
}

/// What the rows' badges and filters are computed from: folded headword sets, read once per load.
public struct HistoryBadgeSets: Sendable, Equatable {
    public var notes: Set<String> = []
    public var cards: Set<String> = []
    public var studied: Set<String> = []
    /// Refined files in the refined folder, by `TextNormalization.rewriteKey` of their names.
    public var refined: Set<String> = []
    public init(notes: Set<String> = [], cards: Set<String> = [], studied: Set<String> = [], refined: Set<String> = []) {
        self.notes = notes; self.cards = cards; self.studied = studied; self.refined = refined
    }

    public func hasNote(_ e: HistoryEntry) -> Bool { notes.contains(e.key) }
    public func hasCard(_ e: HistoryEntry) -> Bool { cards.contains(e.key) }
    public func isStudied(_ e: HistoryEntry) -> Bool { studied.contains(e.key) }
    public func hasRefinedFile(_ e: HistoryEntry) -> Bool { refined.contains(TextNormalization.rewriteKey(e.headword)) }
}

public struct HistoryDayGroup: Sendable, Equatable, Identifiable {
    public var day: String
    public var label: String
    public var entries: [HistoryEntry]
    public var id: String { day }
}

public enum HistoryList {
    public static func matches(_ e: HistoryEntry, filter: HistoryFilter, sets: HistoryBadgeSets) -> Bool {
        switch filter {
        case .all: true
        case .english: !e.isKorean
        case .korean: e.isKorean
        case .withNotesOrCards: sets.hasNote(e) || sets.hasCard(e)
        // Refined entries cover English words; a Korean word is never "not refined yet".
        case .notRefinedYet: !e.isKorean && !sets.hasRefinedFile(e)
        }
    }

    /// Entries that match the filter and the search text (folded, anywhere in the word), order kept.
    public static func filtered(_ entries: [HistoryEntry], query: String, filter: HistoryFilter, sets: HistoryBadgeSets) -> [HistoryEntry] {
        let q = TextNormalization.foldedKey(query)
        return entries.filter { e in
            (q.isEmpty || e.key.contains(q)) && matches(e, filter: filter, sets: sets)
        }
    }

    /// Entries (newest first) grouped by day: Today, Yesterday, a weekday within the week, then dates.
    public static func groups(_ entries: [HistoryEntry], now: Date = Date(), calendar: Calendar = .current) -> [HistoryDayGroup] {
        var out: [HistoryDayGroup] = []
        for e in entries {
            if let last = out.last, last.day == e.day { out[out.count - 1].entries.append(e) } else {
                out.append(HistoryDayGroup(day: e.day, label: dayLabel(e.day, now: now, calendar: calendar), entries: [e]))
            }
        }
        return out
    }

    private static func parse(_ day: String, calendar: Calendar) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// "Today", "Yesterday", "Monday" (within the last week), "Nov 3", "Nov 3, 2025" (another year).
    public static func dayLabel(_ day: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let d = parse(day, calendar: calendar) else { return day }
        let start = calendar.startOfDay(for: now)
        let diff = calendar.dateComponents([.day], from: d, to: start).day ?? 0
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US"); f.calendar = calendar; f.timeZone = calendar.timeZone
        switch diff {
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2...6: f.dateFormat = "EEEE"
        default: f.dateFormat = calendar.component(.year, from: d) == calendar.component(.year, from: start) ? "MMM d" : "MMM d, yyyy"
        }
        return f.string(from: d)
    }

    /// Arrow keys: the id one step up (-1) or down (+1) the visible list, stopping at the ends; nothing selected starts at the top.
    public static func move(selected: Int64?, in ids: [Int64], by delta: Int) -> Int64? {
        guard !ids.isEmpty else { return nil }
        guard let selected, let i = ids.firstIndex(of: selected) else { return delta >= 0 ? ids.first : ids.last }
        return ids[min(max(i + delta, 0), ids.count - 1)]
    }
}
