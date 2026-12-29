import Foundation
import SQLite3

/// Where a note or card points in the dictionary: dictionary id + headword + sense anchor.
/// This is a reference only. The entry text itself is never stored.
public struct SenseRef: Sendable, Hashable, Codable {
    public var dictionary: DictionaryID
    public var headword: String
    /// "p1.s2" = part-of-speech section 1, sense 2 (as the dictionary numbers it); "" = the whole entry.
    public var anchor: String
    /// The sense tag used on cards: "N2" for noun sense 2, "V1", "A3".
    public var tag: String
    /// A short fingerprint of the sense's definition when the note or card was written (8 hex digits of a hash,
    /// not the text), so a dictionary update that renumbers senses is noticed instead of silently pointing elsewhere.
    public var hint: String
    /// Which homonym of the headword in that dictionary (bear¹ = 1, bear² = 2); 0 = the headword has one entry.
    public var homonym: Int

    public init(dictionary: DictionaryID, headword: String, anchor: String = "", tag: String = "", hint: String = "", homonym: Int = 0) {
        self.dictionary = dictionary
        self.headword = headword
        self.anchor = anchor
        self.tag = tag
        self.hint = hint
        self.homonym = homonym
    }

    /// Whether this ref points into the given entry (dictionary + headword + homonym). Sense numbers
    /// ("p1.s2") only mean something inside their own entry.
    public func isIn(dictionary: DictionaryID, headword: String, homonym: Int) -> Bool {
        self.dictionary == dictionary && self.headword == headword && self.homonym == homonym
    }

    /// The part of speech the sense tag names ("N2" → "noun"), so a card sent while another entry is open
    /// still gets its own part of speech, from the reference alone.
    public var partOfSpeechFromTag: String {
        let letters = tag.prefix { $0.isLetter }
        let table = ["Adv": "adverb", "A": "adjective", "N": "noun", "V": "verb", "P": "preposition", "C": "conjunction",
                     "Pron": "pronoun", "Ex": "exclamation", "Abbr": "abbreviation"]
        return table[String(letters)] ?? ""
    }

    /// FNV-1a of the folded definition, as 8 hex digits. One-way: the definition can't be read back from it.
    public static func hint(forDefinition definition: String) -> String {
        let folded = definition.lowercased().filter { $0.isLetter || $0.isNumber }
        guard !folded.isEmpty else { return "" }
        var h: UInt32 = 2_166_136_261
        for b in folded.utf8 { h ^= UInt32(b); h = h &* 16_777_619 }
        return String(format: "%08x", h)
    }

    /// "p2.s3" → (2, 3).
    public var parts: (pos: Int, sense: Int)? {
        let bits = anchor.split(separator: ".")
        guard bits.count == 2, bits[0].hasPrefix("p"), bits[1].hasPrefix("s"),
              let p = Int(bits[0].dropFirst()), let s = Int(bits[1].dropFirst()) else { return nil }
        return (p, s)
    }

    public static func anchor(pos: Int, sense: Int) -> String { "p\(pos).s\(sense)" }

    /// Korean dictionary senses printed on two tiers ("1." then ①②…) are numbered major × 100 + circled
    /// (먹다² 1.③ = 103), so a sense number stays one integer everywhere. One-tier senses keep their own number.
    public static let compositeBase = 100

    /// ① → 1 … ⑳ → 20, ㉑ → 21 … ㊿ → 50; anything else → 0.
    public static func circledValue(_ c: Character) -> Int {
        guard let u = c.unicodeScalars.first?.value, c.unicodeScalars.count == 1 else { return 0 }
        switch u {
        case 0x2460...0x2473: return Int(u - 0x2460) + 1
        case 0x3251...0x325F: return Int(u - 0x3251) + 21
        case 0x32B1...0x32BF: return Int(u - 0x32B1) + 36
        default: return 0
        }
    }

    /// 3 → "③" (1–50), otherwise the digits.
    public static func circled(_ n: Int) -> String {
        let scalar: UInt32? = switch n {
        case 1...20: 0x2460 + UInt32(n - 1)
        case 21...35: 0x3251 + UInt32(n - 21)
        case 36...50: 0x32B1 + UInt32(n - 36)
        default: nil
        }
        return scalar.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "\(n)"
    }

    /// The sense number as the dictionary prints it: 2 → "2", 103 → "1③".
    public static func printedNumber(_ n: Int) -> String {
        n >= compositeBase ? "\(n / compositeBase)\(circled(n % compositeBase))" : "\(n)"
    }

    /// The sense number in a tag: 2 → "2", 103 → "1.3" (tags stay plain ASCII).
    public static func tagNumber(_ n: Int) -> String {
        n >= compositeBase ? "\(n / compositeBase).\(n % compositeBase)" : "\(n)"
    }

    /// Sense tag from a part-of-speech label and sense number: ("noun", 2) → "N2", ("명사", 1) → "N1".
    public static func tag(posLabel: String, sense: Int) -> String {
        let l = posLabel.lowercased().trimmingCharacters(in: .whitespaces)
        let table: [(String, String)] = [
            ("adverb", "Adv"), ("adjective", "A"), ("noun", "N"), ("verb", "V"), ("preposition", "P"),
            ("conjunction", "C"), ("pronoun", "Pron"), ("exclamation", "Ex"), ("abbreviation", "Abbr"),
            ("부사", "Adv"), ("형용사", "A"), ("대명사", "Pron"), ("명사", "N"), ("동사", "V"), ("타동사", "V"), ("자동사", "V"),
            ("전치사", "P"), ("접속사", "C"), ("감탄사", "Ex"),
            ("adv", "Adv"), ("adj", "A"), ("n.", "N"), ("v.", "V"),
        ]
        let letter = table.first { l.hasPrefix($0.0) }?.1 ?? ""
        return sense > 0 ? "\(letter)\(tagNumber(sense))" : letter
    }
}

public struct PageNote: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case own, clip }
    public var id: Int64 = 0
    public var ref: SenseRef
    public var kind: Kind = .own
    /// The owner's own words (or, for a clipping, the quoted passage from the web page).
    public var body: String
    public var sourceURL: String = ""
    public var sourceTitle: String = ""
    public var created = Date()
    public var updated = Date()

    public init(id: Int64 = 0, ref: SenseRef, kind: Kind = .own, body: String, sourceURL: String = "", sourceTitle: String = "") {
        self.id = id; self.ref = ref; self.kind = kind; self.body = body
        self.sourceURL = sourceURL; self.sourceTitle = sourceTitle
    }

    /// "en.wikipedia.org › Fault (geology)"
    public var sourceLine: String {
        let host = URL(string: sourceURL)?.host ?? sourceURL
        if sourceTitle.isEmpty { return host }
        return host.isEmpty ? sourceTitle : "\(host) › \(sourceTitle)"
    }
}

/// A hand-written card. Everything in it is the owner's text; nothing is drafted for them.
public struct PageCard: Sendable, Hashable, Identifiable {
    public enum Status: String, Sendable {
        /// Written, not sent.
        case draft
        /// Send was pressed while Anki was unreachable: it goes out the next time Anki answers.
        case waiting
        case sent
        /// Anki answered with an error (duplicate, missing deck…); `lastError` says which.
        case failed
    }

    public var id: Int64 = 0
    public var ref: SenseRef
    /// "nobility (N2)"
    public var front: String
    /// The owner's definition, in their own words.
    public var definition: String
    /// Where the word was met: the sentence.
    public var context: String = ""
    /// Book, article or URL.
    public var source: String = ""
    public var recognition = true
    public var production = false
    public var deck = "Default"
    public var status: Status = .draft
    /// The Anki note made for each direction, kept separately so a retry adds only what is missing.
    public var recognitionNoteID: Int64?
    public var productionNoteID: Int64?
    public var lastError = ""
    public var created = Date()
    public var updated = Date()
    public var sentAt: Date?
    /// This card's own stable id (a UUID, set when the card is first saved). Every Anki note MacDict adds for the card
    /// carries it as the tag `macdict::id::<uid>`, so a note can be proven to be this card's own (never matched by front text).
    public var uid = ""
    /// `contentFingerprint` of the text that went to Anki at the last send or update ("" = never sent, or unknown).
    public var sentFingerprint = ""

    public init(id: Int64 = 0, ref: SenseRef, front: String, definition: String, context: String = "", source: String = "",
                recognition: Bool = true, production: Bool = false, deck: String = "Default") {
        self.id = id; self.ref = ref; self.front = front; self.definition = definition
        self.context = context; self.source = source; self.recognition = recognition
        self.production = production; self.deck = deck
    }

    /// Every Anki note id of this card (recognition first). Setting it fills the chosen directions in order.
    public var ankiNoteIDs: [Int64] {
        get { [recognitionNoteID, productionNoteID].compactMap { $0 } }
        set {
            var rest = newValue[...]
            recognitionNoteID = recognition ? rest.popFirst() : nil
            productionNoteID = production ? rest.popFirst() : nil
        }
    }

    /// A one-way hash of the card's text that goes into its Anki notes (front, definition, context, source).
    public var contentFingerprint: String {
        let joined = [front, definition, context, source].joined(separator: "\u{1}")
        var h: UInt64 = 14_695_981_039_346_656_037
        for b in joined.utf8 { h ^= UInt64(b); h = h &* 1_099_511_628_211 }
        return String(format: "%016llx", h)
    }

    /// The card is in Anki, but its text was edited after it was sent: Anki still has the earlier version
    /// until the owner presses Update in Anki.
    public var editedSinceSent: Bool {
        (recognitionNoteID != nil || productionNoteID != nil) && !sentFingerprint.isEmpty && sentFingerprint != contentFingerprint
    }

    /// Every direction the card asks for already has its note in Anki.
    public var isFullyInAnki: Bool {
        (recognition || production) && (!recognition || recognitionNoteID != nil) && (!production || productionNoteID != nil)
    }

    /// "r:1700…,p:1700…" in the anki_note_ids column (a bare "1,2" from earlier builds reads in order).
    var noteIDColumn: String {
        [recognitionNoteID.map { "r:\($0)" }, productionNoteID.map { "p:\($0)" }].compactMap { $0 }.joined(separator: ",")
    }

    mutating func readNoteIDColumn(_ text: String) {
        let bits = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        recognitionNoteID = nil; productionNoteID = nil
        if bits.contains(where: { $0.hasPrefix("r:") || $0.hasPrefix("p:") }) {
            for b in bits {
                if b.hasPrefix("r:") { recognitionNoteID = Int64(b.dropFirst(2)) }
                if b.hasPrefix("p:") { productionNoteID = Int64(b.dropFirst(2)) }
            }
        } else {
            ankiNoteIDs = bits.compactMap { Int64($0) }
        }
    }

    /// Default front: "nobility (N2)", or just the headword when no sense is known.
    public static func defaultFront(for ref: SenseRef) -> String {
        ref.tag.isEmpty ? ref.headword : "\(ref.headword) (\(ref.tag))"
    }
}

public enum PageStoreError: Error, CustomStringConvertible {
    case sqlite(String)
    case refused(String)
    public var description: String {
        switch self {
        case .sqlite(let m): "SQLite: \(m)"
        case .refused(let m): m
        }
    }
}

/// The owner's page: notes, cards and (optionally) "looked up from here" references, in SQLite.
/// Holds only references (dictionary id + headword + sense anchor) and the owner's own text,
/// never dictionary entries: there is no column that could hold one, and over-long text is refused.
public final class PageStore: @unchecked Sendable {
    /// Longest text accepted in any one field. A full entry is far longer than any note.
    public static let maxFieldLength = 4000

    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    public let path: String

    /// `path` ":memory:" gives a throwaway store (tests, snapshots).
    public init(path: String) throws {
        self.path = path
        if path != ":memory:" {
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw PageStoreError.sqlite("cannot open \(path)")
        }
        try migrate()
    }

    deinit { sqlite3_close(db) }

    /// ~/Library/Application Support/MacDict Community/page.sqlite (MACDICT_COMMUNITY_STORE overrides it).
    public static var defaultPath: String {
        if let p = ProcessInfo.processInfo.environment["MACDICT_COMMUNITY_STORE"], !p.isEmpty { return p }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("MacDict Community/page.sqlite").path
    }

    private func migrate() throws {
        try exec("""
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS notes (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            dict_id TEXT NOT NULL, headword TEXT NOT NULL, sense_anchor TEXT NOT NULL DEFAULT '', sense_tag TEXT NOT NULL DEFAULT '',
            kind TEXT NOT NULL DEFAULT 'own', body TEXT NOT NULL,
            source_url TEXT NOT NULL DEFAULT '', source_title TEXT NOT NULL DEFAULT '',
            created REAL NOT NULL, updated REAL NOT NULL);
        CREATE INDEX IF NOT EXISTS notes_word ON notes(headword);
        CREATE TABLE IF NOT EXISTS cards (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            dict_id TEXT NOT NULL, headword TEXT NOT NULL, sense_anchor TEXT NOT NULL DEFAULT '', sense_tag TEXT NOT NULL DEFAULT '',
            front TEXT NOT NULL, definition TEXT NOT NULL, context TEXT NOT NULL DEFAULT '', source TEXT NOT NULL DEFAULT '',
            recognition INTEGER NOT NULL DEFAULT 1, production INTEGER NOT NULL DEFAULT 0,
            deck TEXT NOT NULL DEFAULT 'Default', status TEXT NOT NULL DEFAULT 'draft',
            anki_note_ids TEXT NOT NULL DEFAULT '', last_error TEXT NOT NULL DEFAULT '',
            created REAL NOT NULL, updated REAL NOT NULL, sent_at REAL);
        CREATE INDEX IF NOT EXISTS cards_word ON cards(headword);
        CREATE TABLE IF NOT EXISTS lookups (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            parent TEXT NOT NULL, child TEXT NOT NULL, created REAL NOT NULL,
            UNIQUE(parent, child));
        """)
        // Added after the first M2 build: the sense fingerprint (a hash, never the definition itself).
        for table in ["notes", "cards"] {
            let cols = try columns(of: table)
            if !cols.contains("sense_hint") { try exec("ALTER TABLE \(table) ADD COLUMN sense_hint TEXT NOT NULL DEFAULT ''") }
            // Added in M2 round 3: which homonym (bear¹ / bear²) the note or card belongs to.
            if !cols.contains("sense_homonym") { try exec("ALTER TABLE \(table) ADD COLUMN sense_homonym INTEGER NOT NULL DEFAULT 0") }
        }
        // Added in M2-fix: each card's own stable id (tags its Anki notes) and the fingerprint of what was sent.
        let cardCols = try columns(of: "cards")
        if !cardCols.contains("uid") {
            try exec("ALTER TABLE cards ADD COLUMN uid TEXT NOT NULL DEFAULT ''")
        }
        try exec("UPDATE cards SET uid = lower(hex(randomblob(16))) WHERE uid = ''")
        try exec("CREATE UNIQUE INDEX IF NOT EXISTS cards_uid ON cards(uid)")
        // M3 · Self-test: senses marked studied, and each Got it / Not yet. References and counts only.
        try exec("""
        CREATE TABLE IF NOT EXISTS studied (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            dict_id TEXT NOT NULL, headword TEXT NOT NULL, sense_homonym INTEGER NOT NULL DEFAULT 0,
            sense_anchor TEXT NOT NULL, sense_tag TEXT NOT NULL DEFAULT '', sense_hint TEXT NOT NULL DEFAULT '',
            created REAL NOT NULL, last_result TEXT NOT NULL DEFAULT '', last_tested REAL,
            got_count INTEGER NOT NULL DEFAULT 0, not_yet_count INTEGER NOT NULL DEFAULT 0,
            UNIQUE(dict_id, headword, sense_homonym, sense_anchor));
        CREATE INDEX IF NOT EXISTS studied_word ON studied(headword);
        CREATE TABLE IF NOT EXISTS test_results (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            studied_id INTEGER NOT NULL, result TEXT NOT NULL, at REAL NOT NULL);
        """)
        // M4 · Difficulty dots: the AI estimate per entry (sense anchors → level 1–6) and the fingerprint of the
        // entry's senses it was made for. Anchors, small numbers and a hash only; never dictionary text.
        try exec("""
        CREATE TABLE IF NOT EXISTS difficulty (
            dict_id TEXT NOT NULL, headword TEXT NOT NULL, sense_homonym INTEGER NOT NULL DEFAULT 0,
            fingerprint TEXT NOT NULL, levels TEXT NOT NULL, computed REAL NOT NULL,
            PRIMARY KEY(dict_id, headword, sense_homonym));
        """)
        // C · Compare mode: the owner's review of refined entries. Verdicts, tags, the owner's own comments, sense ids and a
        // digest (hashes, glosses and patterns of the refined file at the last review); never dictionary text.
        try exec("""
        CREATE TABLE IF NOT EXISTS review_entry (
            word TEXT PRIMARY KEY, verdict TEXT NOT NULL DEFAULT 'not_reviewed', comment TEXT NOT NULL DEFAULT '',
            base_hash TEXT NOT NULL DEFAULT '', base_spec TEXT NOT NULL DEFAULT '', base_modified REAL,
            digest TEXT NOT NULL DEFAULT '', reviewed REAL, updated REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS review_sense (
            word TEXT NOT NULL, sense_id TEXT NOT NULL, tags TEXT NOT NULL DEFAULT '', comment TEXT NOT NULL DEFAULT '',
            version_hash TEXT NOT NULL DEFAULT '', updated REAL NOT NULL,
            PRIMARY KEY(word, sense_id));
        """)
        try migrateHistory()
        // Compare (learning): refined senses the owner marked as known. The word and the refined sense id only.
        try exec("""
        CREATE TABLE IF NOT EXISTS known_sense (
            word TEXT NOT NULL, sense_id TEXT NOT NULL, created REAL NOT NULL,
            PRIMARY KEY(word, sense_id));
        """)
        if !cardCols.contains("sent_fingerprint") {
            try exec("ALTER TABLE cards ADD COLUMN sent_fingerprint TEXT NOT NULL DEFAULT ''")
            // Cards sent by earlier builds: take what they hold now as what was sent (the best that is known).
            for c in try cards(where: "anki_note_ids != ''", []) {
                try run("UPDATE cards SET sent_fingerprint=? WHERE id=?", [c.contentFingerprint, c.id])
            }
        }
    }

    // MARK: Known senses (Compare)

    /// The refined sense ids of `word` marked as known.
    public func knownSenses(word: String) throws -> Set<String> {
        Set(try query("SELECT sense_id FROM known_sense WHERE word=?", [word]) { r in r.text(0) })
    }

    /// Marks (or unmarks) a refined sense as known. Unmarking removes the mark; nothing else is kept about it.
    public func setKnown(_ known: Bool, word: String, senseID: String) throws {
        try check(word, senseID)
        if known {
            try run("INSERT OR IGNORE INTO known_sense (word, sense_id, created) VALUES (?,?,?)", [word, senseID, Date().timeIntervalSince1970])
        } else {
            try run("DELETE FROM known_sense WHERE word=? AND sense_id=?", [word, senseID])
        }
    }

    // MARK: Notes

    @discardableResult
    public func save(_ note: PageNote) throws -> PageNote {
        try check(note.body, note.sourceURL, note.sourceTitle, note.ref.headword)
        var n = note
        let now = Date()
        n.updated = now
        if n.id == 0 {
            n.created = now
            try run("INSERT INTO notes (dict_id, headword, sense_anchor, sense_tag, sense_hint, sense_homonym, kind, body, source_url, source_title, created, updated) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                    [n.ref.dictionary.rawValue, n.ref.headword, n.ref.anchor, n.ref.tag, n.ref.hint, n.ref.homonym, n.kind.rawValue, n.body, n.sourceURL, n.sourceTitle, n.created.timeIntervalSince1970, now.timeIntervalSince1970])
            n.id = lastID()
        } else {
            try run("UPDATE notes SET sense_anchor=?, sense_tag=?, sense_hint=?, sense_homonym=?, kind=?, body=?, source_url=?, source_title=?, updated=? WHERE id=?",
                    [n.ref.anchor, n.ref.tag, n.ref.hint, n.ref.homonym, n.kind.rawValue, n.body, n.sourceURL, n.sourceTitle, now.timeIntervalSince1970, n.id])
        }
        return n
    }

    /// Notes for a headword (any dictionary), oldest first.
    public func notes(for headword: String) throws -> [PageNote] {
        try query("SELECT id, dict_id, headword, sense_anchor, sense_tag, kind, body, source_url, source_title, created, updated, sense_hint, sense_homonym FROM notes WHERE headword=? ORDER BY created, id", [headword]) { r in
            var n = PageNote(id: r.int(0), ref: SenseRef(dictionary: DictionaryID(rawValue: r.text(1)) ?? .english, headword: r.text(2), anchor: r.text(3), tag: r.text(4), hint: r.text(11), homonym: Int(r.int(12))),
                             kind: PageNote.Kind(rawValue: r.text(5)) ?? .own, body: r.text(6), sourceURL: r.text(7), sourceTitle: r.text(8))
            n.created = Date(timeIntervalSince1970: r.double(9)); n.updated = Date(timeIntervalSince1970: r.double(10))
            return n
        }
    }

    /// Removing a note is an explicit owner action; the row moves to nothing else (SQLite keeps no copy).
    public func deleteNote(id: Int64) throws { try run("DELETE FROM notes WHERE id=?", [id]) }

    // MARK: Cards

    @discardableResult
    public func save(_ card: PageCard) throws -> PageCard {
        try check(card.front, card.definition, card.context, card.source, card.ref.headword)
        var c = card
        let now = Date()
        c.updated = now
        let ids = c.noteIDColumn
        if c.id == 0 {
            c.created = now
            if c.uid.isEmpty { c.uid = UUID().uuidString.lowercased() }
            try run("""
            INSERT INTO cards (dict_id, headword, sense_anchor, sense_tag, sense_hint, sense_homonym, front, definition, context, source, recognition, production, deck, status, anki_note_ids, last_error, created, updated, sent_at, uid, sent_fingerprint)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            """, [c.ref.dictionary.rawValue, c.ref.headword, c.ref.anchor, c.ref.tag, c.ref.hint, c.ref.homonym, c.front, c.definition, c.context, c.source,
                  c.recognition ? 1 : 0, c.production ? 1 : 0, c.deck, c.status.rawValue, ids, c.lastError,
                  c.created.timeIntervalSince1970, now.timeIntervalSince1970, c.sentAt?.timeIntervalSince1970 as Any, c.uid, c.sentFingerprint])
            c.id = lastID()
        } else {
            try run("""
            UPDATE cards SET sense_anchor=?, sense_tag=?, sense_hint=?, sense_homonym=?, front=?, definition=?, context=?, source=?, recognition=?, production=?, deck=?, status=?, anki_note_ids=?, last_error=?, updated=?, sent_at=? WHERE id=?
            """, [c.ref.anchor, c.ref.tag, c.ref.hint, c.ref.homonym, c.front, c.definition, c.context, c.source, c.recognition ? 1 : 0, c.production ? 1 : 0,
                  c.deck, c.status.rawValue, ids, c.lastError, now.timeIntervalSince1970, c.sentAt?.timeIntervalSince1970 as Any, c.id])
            // The uid and the sent fingerprint belong to the store (set at insert and by sends); an edit never changes them.
            if let stored = try self.card(id: c.id) { c.uid = stored.uid; c.sentFingerprint = stored.sentFingerprint }
        }
        return c
    }

    public func cards(for headword: String) throws -> [PageCard] {
        try cards(where: "headword=?", [headword])
    }

    public func cards(status: PageCard.Status) throws -> [PageCard] {
        try cards(where: "status=?", [status.rawValue])
    }

    public func card(id: Int64) throws -> PageCard? {
        try cards(where: "id=?", [id]).first
    }

    public func deleteCard(id: Int64) throws { try run("DELETE FROM cards WHERE id=?", [id]) }

    /// Records a send's result on the card's Anki columns only (status, note ids, error, sent time), so an edit
    /// the owner saved while the send was in flight is kept. Returns the card as stored, or nil if it was deleted.
    @discardableResult
    public func updateSendState(id: Int64, status: PageCard.Status, recognitionNoteID: Int64?, productionNoteID: Int64?,
                                lastError: String, sentAt: Date?, sentFingerprint: String? = nil) throws -> PageCard? {
        try check(lastError)
        var probe = PageCard(ref: SenseRef(dictionary: .english, headword: ""), front: "", definition: "")
        probe.recognitionNoteID = recognitionNoteID; probe.productionNoteID = productionNoteID
        try run("UPDATE cards SET status=?, anki_note_ids=?, last_error=?, sent_at=? WHERE id=?",
                [status.rawValue, probe.noteIDColumn, String(lastError.prefix(Self.maxFieldLength)), sentAt?.timeIntervalSince1970 as Any, id])
        if let sentFingerprint { try run("UPDATE cards SET sent_fingerprint=? WHERE id=?", [sentFingerprint, id]) }
        return try card(id: id)
    }

    private func cards(where clause: String, _ args: [Any]) throws -> [PageCard] {
        try query("""
        SELECT id, dict_id, headword, sense_anchor, sense_tag, front, definition, context, source, recognition, production, deck, status, anki_note_ids, last_error, created, updated, sent_at, sense_hint, sense_homonym, uid, sent_fingerprint
        FROM cards WHERE \(clause) ORDER BY created, id
        """, args) { r in
            var c = PageCard(id: r.int(0), ref: SenseRef(dictionary: DictionaryID(rawValue: r.text(1)) ?? .english, headword: r.text(2), anchor: r.text(3), tag: r.text(4), hint: r.text(18), homonym: Int(r.int(19))),
                             front: r.text(5), definition: r.text(6), context: r.text(7), source: r.text(8),
                             recognition: r.int(9) != 0, production: r.int(10) != 0, deck: r.text(11))
            c.status = PageCard.Status(rawValue: r.text(12)) ?? .draft
            c.readNoteIDColumn(r.text(13))
            c.lastError = r.text(14)
            c.created = Date(timeIntervalSince1970: r.double(15)); c.updated = Date(timeIntervalSince1970: r.double(16))
            c.sentAt = r.isNull(17) ? nil : Date(timeIntervalSince1970: r.double(17))
            c.uid = r.text(20)
            c.sentFingerprint = r.text(21)
            return c
        }
    }

    // MARK: Looked up from here (only when the owner turns on keeping it)

    /// `child` is a word looked up from `parent`'s entry, or "web:<query>" for a web search made from it.
    public func recordLookup(parent: String, child: String) throws {
        try check(parent, child)
        try run("INSERT OR IGNORE INTO lookups (parent, child, created) VALUES (?,?,?)", [parent, child, Date().timeIntervalSince1970])
    }

    public func lookups(from parent: String) throws -> [String] {
        try query("SELECT child FROM lookups WHERE parent=? ORDER BY created, id", [parent]) { $0.text(0) }
    }

    /// Every kept parent → children pair (Looked up from here rebuilds its chains from these).
    public func allLookups() throws -> [(parent: String, child: String)] {
        try query("SELECT parent, child FROM lookups ORDER BY created, id", []) { ($0.text(0), $0.text(1)) }
    }

    // MARK: Studied senses (Self-test)

    /// Marks senses studied (an explicit owner action). Senses already marked keep their results.
    /// Returns how many were newly marked.
    @discardableResult
    public func markStudied(_ refs: [SenseRef]) throws -> Int {
        var added = 0
        for r in refs where r.parts != nil {
            try check(r.headword, r.anchor, r.tag, r.hint)
            let before = try studyMark(for: r)
            try run("INSERT OR IGNORE INTO studied (dict_id, headword, sense_homonym, sense_anchor, sense_tag, sense_hint, created) VALUES (?,?,?,?,?,?,?)",
                    [r.dictionary.rawValue, r.headword, r.homonym, r.anchor, r.tag, r.hint, Date().timeIntervalSince1970])
            if before == nil { added += 1 }
        }
        return added
    }

    /// Unmarking is an explicit owner action; its results go with it.
    public func unmarkStudied(id: Int64) throws {
        try run("DELETE FROM test_results WHERE studied_id=?", [id])
        try run("DELETE FROM studied WHERE id=?", [id])
    }

    /// The marks in one entry (dictionary + headword + homonym), in sense order.
    public func studyMarks(dictionary: DictionaryID, headword: String, homonym: Int) throws -> [StudyMark] {
        try studyMarks(where: "dict_id=? AND headword=? AND sense_homonym=?", [dictionary.rawValue, headword, homonym]).sorted { $0.order < $1.order }
    }

    /// Every mark for a headword, in any dictionary or homonym.
    public func studyMarks(for headword: String) throws -> [StudyMark] {
        try studyMarks(where: "headword=?", [headword])
    }

    public func studyMark(for ref: SenseRef) throws -> StudyMark? {
        try studyMarks(where: "dict_id=? AND headword=? AND sense_homonym=? AND sense_anchor=?",
                       [ref.dictionary.rawValue, ref.headword, ref.homonym, ref.anchor]).first
    }

    /// Got it / Not yet for one mark: kept as the last result (the ring on the dot) and in the history.
    @discardableResult
    public func recordResult(_ result: StudyResult, forMark id: Int64, at date: Date = Date()) throws -> StudyMark? {
        let column = result == .gotIt ? "got_count" : "not_yet_count"
        try run("UPDATE studied SET last_result=?, last_tested=?, \(column)=\(column)+1 WHERE id=?", [result.rawValue, date.timeIntervalSince1970, id])
        try run("INSERT INTO test_results (studied_id, result, at) SELECT id, ?, ? FROM studied WHERE id=?", [result.rawValue, date.timeIntervalSince1970, id])
        return try studyMarks(where: "id=?", [id]).first
    }

    /// The history of one mark, oldest first.
    public func results(forMark id: Int64) throws -> [StudyResult] {
        try query("SELECT result FROM test_results WHERE studied_id=? ORDER BY at, id", [id]) { StudyResult(rawValue: $0.text(0)) }.compactMap { $0 }
    }

    private func studyMarks(where clause: String, _ args: [Any]) throws -> [StudyMark] {
        try query("""
        SELECT id, dict_id, headword, sense_homonym, sense_anchor, sense_tag, sense_hint, created, last_result, last_tested, got_count, not_yet_count
        FROM studied WHERE \(clause) ORDER BY created, id
        """, args) { r in
            StudyMark(id: r.int(0),
                      ref: SenseRef(dictionary: DictionaryID(rawValue: r.text(1)) ?? .english, headword: r.text(2), anchor: r.text(4), tag: r.text(5),
                                    hint: r.text(6), homonym: Int(r.int(3))),
                      markedAt: Date(timeIntervalSince1970: r.double(7)), lastResult: StudyResult(rawValue: r.text(8)),
                      lastTested: r.isNull(9) ? nil : Date(timeIntervalSince1970: r.double(9)),
                      gotCount: Int(r.int(10)), notYetCount: Int(r.int(11)))
        }
    }

    // MARK: Phrase pages kept under a typed phrase (M4 fix)

    /// Moves what earlier builds kept under a typed phrase that is not a headword in `dictionary` ("make up for",
    /// which Korean–English frames as its "make up" section) to the section's own page (`to`). Only rows of that
    /// dictionary and homonym move, so a real page of the same name elsewhere (NOAD's own "make up for") stays.
    /// Notes, cards (their Anki ids and sent state too) and marks move; a mark already on the same sense of the
    /// target keeps one row with both counts and the whole history. A cached difficulty estimate moves unless the
    /// target has its own. Returns how many rows moved.
    @discardableResult
    public func movePhrasePage(from old: String, to new: String, dictionary: DictionaryID, homonym: Int = 0) throws -> Int {
        guard !old.isEmpty, !new.isEmpty, old != new else { return 0 }
        try check(new)
        let d = dictionary.rawValue
        try begin()
        do {
            var moved = 0
            moved += try run("UPDATE notes SET headword=? WHERE dict_id=? AND headword=? AND sense_homonym=?", [new, d, old, homonym])
            moved += try run("UPDATE cards SET headword=? WHERE dict_id=? AND headword=? AND sense_homonym=?", [new, d, old, homonym])
            for m in try studyMarks(where: "dict_id=? AND headword=? AND sense_homonym=?", [d, old, homonym]) {
                var target = m.ref
                target.headword = new
                if let t = try studyMark(for: target) {
                    // Both marks were on the same sense: one row keeps the sum, the newest result and all results.
                    let newerIsOld = (m.lastTested ?? .distantPast) > (t.lastTested ?? .distantPast)
                    let last = newerIsOld ? m : t
                    try run("UPDATE studied SET got_count=?, not_yet_count=?, last_result=?, last_tested=?, created=? WHERE id=?",
                            [t.gotCount + m.gotCount, t.notYetCount + m.notYetCount, last.lastResult?.rawValue ?? "",
                             last.lastTested?.timeIntervalSince1970 as Double? as Any,
                             min(t.markedAt, m.markedAt).timeIntervalSince1970, t.id])
                    try run("UPDATE test_results SET studied_id=? WHERE studied_id=?", [t.id, m.id])
                    try run("DELETE FROM studied WHERE id=?", [m.id])
                    moved += 1
                } else {
                    moved += try run("UPDATE studied SET headword=? WHERE id=?", [new, m.id])
                }
            }
            moved += try run("UPDATE OR IGNORE difficulty SET headword=? WHERE dict_id=? AND headword=? AND sense_homonym=?", [new, d, old, homonym])
            try commit()
            return moved
        } catch {
            rollback()
            throw error
        }
    }

    // MARK: Difficulty dots (M4)

    /// The cached AI estimate for one entry, if any.
    public func difficulty(dictionary: DictionaryID, headword: String, homonym: Int) throws -> DifficultyEstimate? {
        try query("SELECT fingerprint, levels, computed FROM difficulty WHERE dict_id=? AND headword=? AND sense_homonym=?",
                  [dictionary.rawValue, headword, homonym]) { r in
            DifficultyEstimate(levels: DifficultyEstimate.decodeLevels(r.text(1)), fingerprint: r.text(0),
                               computedAt: Date(timeIntervalSince1970: r.double(2)))
        }.first
    }

    /// Caches (or replaces) one entry's estimate.
    public func saveDifficulty(_ e: DifficultyEstimate, dictionary: DictionaryID, headword: String, homonym: Int) throws {
        let levels = e.encodedLevels
        try check(headword, e.fingerprint, levels)
        try run("INSERT OR REPLACE INTO difficulty (dict_id, headword, sense_homonym, fingerprint, levels, computed) VALUES (?,?,?,?,?,?)",
                [dictionary.rawValue, headword, homonym, e.fingerprint, levels, e.computedAt.timeIntervalSince1970])
    }

    // MARK: Review of refined entries (C · Compare mode)

    public struct StoredReview: Sendable, Equatable {
        public var word: String
        public var verdict: ReviewStatus
        public var comment: String
        /// The refined file version the owner last settled a verdict on (the baseline for "changed since your review").
        public var baseHash: String
        public var baseSpec: String
        public var baseModified: Date?
        public var digest: String
        public var reviewed: Date?
        public var updated: Date
        public init(word: String, verdict: ReviewStatus = .notReviewed, comment: String = "", baseHash: String = "", baseSpec: String = "",
                    baseModified: Date? = nil, digest: String = "", reviewed: Date? = nil, updated: Date = Date()) {
            self.word = word; self.verdict = verdict; self.comment = comment; self.baseHash = baseHash; self.baseSpec = baseSpec
            self.baseModified = baseModified; self.digest = digest; self.reviewed = reviewed; self.updated = updated
        }
    }

    public struct StoredSenseFeedback: Sendable, Equatable {
        public var word: String
        public var senseID: String
        public var tags: [String]
        public var comment: String
        public var versionHash: String
        public var updated: Date
        public init(word: String, senseID: String, tags: [String], comment: String, versionHash: String, updated: Date = Date()) {
            self.word = word; self.senseID = senseID; self.tags = tags; self.comment = comment; self.versionHash = versionHash; self.updated = updated
        }
        public var isEmpty: Bool { tags.isEmpty && comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public func review(for word: String) throws -> StoredReview? {
        try query("SELECT verdict, comment, base_hash, base_spec, base_modified, digest, reviewed, updated FROM review_entry WHERE word=?", [word]) { r in
            StoredReview(word: word, verdict: ReviewStatus(rawValue: r.text(0)) ?? .notReviewed, comment: r.text(1), baseHash: r.text(2),
                         baseSpec: r.text(3), baseModified: r.isNull(4) ? nil : Date(timeIntervalSince1970: r.double(4)), digest: r.text(5),
                         reviewed: r.isNull(6) ? nil : Date(timeIntervalSince1970: r.double(6)), updated: Date(timeIntervalSince1970: r.double(7)))
        }.first
    }

    public func allReviews() throws -> [StoredReview] {
        try query("SELECT word, verdict, comment, base_hash, base_spec, base_modified, digest, reviewed, updated FROM review_entry", []) { r in
            StoredReview(word: r.text(0), verdict: ReviewStatus(rawValue: r.text(1)) ?? .notReviewed, comment: r.text(2), baseHash: r.text(3),
                         baseSpec: r.text(4), baseModified: r.isNull(5) ? nil : Date(timeIntervalSince1970: r.double(5)), digest: r.text(6),
                         reviewed: r.isNull(7) ? nil : Date(timeIntervalSince1970: r.double(7)), updated: Date(timeIntervalSince1970: r.double(8)))
        }
    }

    public func saveReview(_ v: StoredReview) throws {
        try check(v.word, v.comment)
        try run("""
        INSERT OR REPLACE INTO review_entry (word, verdict, comment, base_hash, base_spec, base_modified, digest, reviewed, updated)
        VALUES (?,?,?,?,?,?,?,?,?)
        """, [v.word, v.verdict.rawValue, v.comment, v.baseHash, v.baseSpec, v.baseModified?.timeIntervalSince1970 as Any,
               v.digest, v.reviewed?.timeIntervalSince1970 as Any, v.updated.timeIntervalSince1970])
    }

    public func senseFeedback(for word: String) throws -> [StoredSenseFeedback] {
        try query("SELECT sense_id, tags, comment, version_hash, updated FROM review_sense WHERE word=? ORDER BY sense_id", [word]) { r in
            StoredSenseFeedback(word: word, senseID: r.text(0), tags: r.text(1).split(separator: ",").map(String.init), comment: r.text(2),
                                versionHash: r.text(3), updated: Date(timeIntervalSince1970: r.double(4)))
        }
    }

    /// An empty note (no tag, no comment) removes the row.
    public func saveSenseFeedback(_ f: StoredSenseFeedback) throws {
        try check(f.word, f.senseID, f.comment)
        if f.isEmpty { try run("DELETE FROM review_sense WHERE word=? AND sense_id=?", [f.word, f.senseID]); return }
        try run("INSERT OR REPLACE INTO review_sense (word, sense_id, tags, comment, version_hash, updated) VALUES (?,?,?,?,?,?)",
                [f.word, f.senseID, f.tags.joined(separator: ","), f.comment, f.versionHash, f.updated.timeIntervalSince1970])
    }

    // MARK: Inspection (tests)

    /// Column names of a table, so tests can show no column holds an entry.
    public func columns(of table: String) throws -> [String] {
        try query("PRAGMA table_info(\(table))", []) { $0.text(1) }
    }

    // MARK: SQLite plumbing

    func check(_ fields: String...) throws {
        for f in fields where f.count > Self.maxFieldLength {
            throw PageStoreError.refused("Text over \(Self.maxFieldLength) characters is not kept (MacDict stores your words, not dictionary entries).")
        }
    }

    /// A transaction holds the store lock from begin() until commit()/rollback(), so threads never interleave inside one.
    func begin() throws {
        lock.lock()
        do { try exec("BEGIN IMMEDIATE") } catch { lock.unlock(); throw error }
    }
    /// On failure the lock stays held: the caller's catch must call rollback(), which releases it.
    func commit() throws { try exec("COMMIT"); lock.unlock() }
    func rollback() { try? exec("ROLLBACK"); lock.unlock() }

    func exec(_ sql: String) throws {
        lock.lock(); defer { lock.unlock() }
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let m = err.map { String(cString: $0) } ?? "error"
            sqlite3_free(err)
            throw PageStoreError.sqlite(m)
        }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func prepare(_ sql: String, _ args: [Any]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw PageStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        for (i, a) in args.enumerated() {
            let idx = Int32(i + 1)
            switch a {
            case let v as String: sqlite3_bind_text(s, idx, v, -1, Self.transient)
            case let v as Int: sqlite3_bind_int64(s, idx, Int64(v))
            case let v as Int64: sqlite3_bind_int64(s, idx, v)
            case let v as Double: sqlite3_bind_double(s, idx, v)
            case let v as Optional<Double>: if let v { sqlite3_bind_double(s, idx, v) } else { sqlite3_bind_null(s, idx) }
            default: sqlite3_bind_null(s, idx)
            }
        }
        return s
    }

    /// Returns how many rows the statement changed.
    @discardableResult
    func run(_ sql: String, _ args: [Any]) throws -> Int {
        lock.lock(); defer { lock.unlock() }
        let s = try prepare(sql, args)
        defer { sqlite3_finalize(s) }
        guard sqlite3_step(s) == SQLITE_DONE else { throw PageStoreError.sqlite(String(cString: sqlite3_errmsg(db))) }
        return Int(sqlite3_changes(db))
    }

    func lastID() -> Int64 {
        lock.lock(); defer { lock.unlock() }
        return sqlite3_last_insert_rowid(db)
    }

    struct Row {
        let s: OpaquePointer
        func text(_ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
        func int(_ i: Int32) -> Int64 { sqlite3_column_int64(s, i) }
        func double(_ i: Int32) -> Double { sqlite3_column_double(s, i) }
        func isNull(_ i: Int32) -> Bool { sqlite3_column_type(s, i) == SQLITE_NULL }
    }

    func query<T>(_ sql: String, _ args: [Any], _ map: (Row) -> T) throws -> [T] {
        lock.lock(); defer { lock.unlock() }
        let s = try prepare(sql, args)
        defer { sqlite3_finalize(s) }
        var out: [T] = []
        while true {
            let rc = sqlite3_step(s)
            if rc == SQLITE_ROW { out.append(map(Row(s: s))) } else if rc == SQLITE_DONE { break } else {
                throw PageStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
            }
        }
        return out
    }
}
