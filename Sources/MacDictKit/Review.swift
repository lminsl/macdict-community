import CryptoKit
import Foundation

// C · Compare mode: the review of refined entries. Everything here is pure or file/store work (no UI):
// the version of a refined file, the review navigator's rows and filters, the quick feedback tags, the ke_map
// resolver that lines refined senses up with Korean–English senses, the sense-level diff since the owner's last
// review, and the exported feedback files. Dictionary text is never stored or exported: only the owner's own words,
// sense ids and ke_map references, plus a digest (hashes, glosses and patterns) of the refined file.

public enum ReviewStatus: String, Sendable, CaseIterable {
    case notReviewed = "not_reviewed"
    case needsWork = "needs_work"
    case approved = "approved"

    public var label: String {
        switch self {
        case .notReviewed: return "Not reviewed"
        case .needsWork: return "Needs work"
        case .approved: return "Approved"
        }
    }

    /// The verdict word the feedback file carries.
    public var exportName: String? {
        switch self {
        case .notReviewed: return nil
        case .needsWork: return "needs_work"
        case .approved: return "approve"
        }
    }
}

/// Quick tags on a refined sense.
public enum FeedbackTag: String, Sendable, CaseIterable {
    case good
    case glossNotOneToOne = "gloss_not_1to1"
    case tooStiff = "too_stiff"
    case wrongPattern = "wrong_pattern"
    case needsExample = "needs_example"
    case exampleWrong = "example_wrong"
    case missingSense = "missing_sense"
    case other

    public var label: String {
        switch self {
        case .good: return "Good"
        case .glossNotOneToOne: return "Gloss not 1-to-1"
        case .tooStiff: return "Too stiff / unnatural Korean"
        case .wrongPattern: return "Wrong pattern"
        case .needsExample: return "Needs example"
        case .exampleWrong: return "Example wrong"
        case .missingSense: return "Missing sense"
        case .other: return "Other"
        }
    }
}

// MARK: Refined file version

/// One refined file as the navigator and the feedback files know it.
public struct RefinedFileInfo: Sendable, Equatable, Identifiable {
    public var word: String
    public var specVersion: String
    /// First 12 hex digits of the SHA-256 of the file: changes whenever the rewrite does.
    public var hash: String
    public var modified: Date
    public var id: String { word }

    public init(word: String, specVersion: String, hash: String, modified: Date) {
        self.word = word; self.specVersion = specVersion; self.hash = hash; self.modified = modified
    }

    /// "round 1", "round 2", "round 3", or the version itself ("v3").
    public var roundLabel: String { isAuto ? "auto" : Self.roundLabel(specVersion: specVersion) }
    /// Written by MacDict's auto-rewrite (`"round": "auto"`).
    public var isAuto = false

    public static func roundLabel(specVersion: String) -> String {
        let v = specVersion.lowercased().trimmingCharacters(in: .whitespaces)
        if v.isEmpty || v.hasPrefix("pilot") { return "round 1" }
        if v.hasPrefix("round") {
            let digits = v.dropFirst(5).prefix { $0.isNumber }
            if !digits.isEmpty { return "round \(digits)" }
        }
        return v
    }

    public static func hash(of data: Data) -> String {
        SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
    }
}

extension RefinedLibrary {
    /// Reads one file's version (hash, spec, modified time). Nil when there is no such file.
    public func info(for word: String) -> RefinedFileInfo? {
        guard let url = fileURL(for: word), let data = try? Data(contentsOf: url) else { return nil }
        return Self.info(word: word, data: data, url: url)
    }

    static func info(word: String, data: Data, url: URL) -> RefinedFileInfo {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date(timeIntervalSince1970: 0)
        var info = RefinedFileInfo(word: word, specVersion: obj?["spec_version"] as? String ?? "", hash: RefinedFileInfo.hash(of: data), modified: modified)
        info.isAuto = obj?["round"] as? String == "auto"
        return info
    }

    /// The file for a word, or nil for anything that is not a plain word.
    public func fileURL(for word: String) -> URL? {
        guard let folder else { return nil }
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty, !key.contains("/"), !key.contains(".."), key.count <= 80 else { return nil }
        let direct = folder.appendingPathComponent(key + ".json")
        if FileManager.default.fileExists(atPath: direct.path) { return direct }
        // O’Clock / o'clock / café / cafe are one word: a file under another spelling of it counts (one word never gets two files).
        let norm = TextNormalization.rewriteKey(key)
        if let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
           let hit = names.sorted().first(where: { $0.hasSuffix(".json") && TextNormalization.rewriteKey(String($0.dropLast(5))) == norm }) {
            return folder.appendingPathComponent(hit)
        }
        return direct
    }

    /// Every refined file with its version, sorted by word.
    public func index() -> [RefinedFileInfo] {
        guard let folder else { return [] }
        return words.compactMap { w in
            let url = folder.appendingPathComponent(w + ".json")
            guard let data = try? Data(contentsOf: url) else { return nil }
            return Self.info(word: w, data: data, url: url)
        }
    }
}

// MARK: Navigator

public struct ReviewRow: Sendable, Equatable, Identifiable {
    public var word: String
    public var roundLabel: String
    public var status: ReviewStatus
    /// The file changed after the owner's last verdict.
    public var updatedSinceReview: Bool
    /// The owner has left tags or comments on some sense (even without a verdict).
    public var hasNotes: Bool
    public var id: String { word }
    public init(word: String, roundLabel: String, status: ReviewStatus, updatedSinceReview: Bool = false, hasNotes: Bool = false) {
        self.word = word; self.roundLabel = roundLabel; self.status = status; self.updatedSinceReview = updatedSinceReview; self.hasNotes = hasNotes
    }
}

public struct ReviewFilter: Sendable, Equatable {
    public var status: ReviewStatus?
    public var round: String?
    public var updatedOnly = false
    public var query = ""
    public init(status: ReviewStatus? = nil, round: String? = nil, updatedOnly: Bool = false, query: String = "") {
        self.status = status; self.round = round; self.updatedOnly = updatedOnly; self.query = query
    }
    public var isActive: Bool { status != nil || round != nil || updatedOnly || !query.isEmpty }

    public func apply(_ rows: [ReviewRow]) -> [ReviewRow] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return rows.filter { r in
            (status == nil || r.status == status) && (round == nil || r.roundLabel == round)
                && (!updatedOnly || r.updatedSinceReview) && (q.isEmpty || r.word.lowercased().contains(q))
        }
    }
}

public enum ReviewNavigator {
    /// The word `step` rows away (j = +1, k = -1) in the filtered list; stays at the ends. With nothing open: first (or last) row.
    public static func move(from word: String?, in rows: [ReviewRow], step: Int) -> String? {
        guard !rows.isEmpty else { return nil }
        guard let word, let i = rows.firstIndex(where: { $0.word == word }) else { return step >= 0 ? rows.first?.word : rows.last?.word }
        return rows[min(max(i + step, 0), rows.count - 1)].word
    }

    /// The rounds present, in order ("round 1", "round 2", …).
    public static func rounds(in rows: [ReviewRow]) -> [String] { Array(Set(rows.map(\.roundLabel))).sorted() }

    public static func counts(_ rows: [ReviewRow]) -> (notReviewed: Int, needsWork: Int, approved: Int) {
        (rows.filter { $0.status == .notReviewed }.count, rows.filter { $0.status == .needsWork }.count, rows.filter { $0.status == .approved }.count)
    }
}

/// Keys of Compare mode. j / k move between words, but never while the owner is typing in a field.
public enum CompareKey: Sendable, Equatable {
    case nextWord, previousWord

    public static func action(characters: String, command: Bool, control: Bool, option: Bool, typing: Bool) -> CompareKey? {
        guard !typing, !command, !control, !option else { return nil }
        switch characters {
        case "j": return .nextWord
        case "k": return .previousWord
        default: return nil
        }
    }
}

// MARK: ke_map

/// One entry of a refined sense's `ke_map` ("vt 1", "lie2 vi 3 (…)", "Muse 2", "idiom enter into ②", "n (반추)").
public struct KEMapRef: Sendable, Equatable {
    public var raw: String
    /// The Korean–English homonym ("lie2" → 2, "lay 3 adj 1" → 3).
    public var homonym: Int?
    /// "n", "vt", "vi", "v", "adj", "adv", …
    public var pos: String?
    public var n: Int?
    public var isIdiom: Bool

    static let posWords: Set<String> = ["n", "noun", "v", "vt", "vi", "adj", "adv", "prep", "conj", "int", "interj", "pron", "aux", "det", "num", "art"]

    public static func parse(_ raw: String) -> KEMapRef {
        var ref = KEMapRef(raw: raw, homonym: nil, pos: nil, n: nil, isIdiom: false)
        var hint = ""
        var s = raw
        // Bracketed Korean part of speech ("entry 2 [감탄사]") is a hint; parenthetical remarks are dropped.
        if let r = s.range(of: #"\[([^\]]*)\]"#, options: .regularExpression) { hint = String(s[r]); s.removeSubrange(r) }
        s = s.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        let tokens = s.split(whereSeparator: { $0 == " " || $0 == "," || $0 == ";" }).map(String.init)
        guard !tokens.isEmpty else { return ref }
        if tokens[0].lowercased() == "idiom" || tokens[0].lowercased() == "phrase" { ref.isIdiom = true; return ref }
        var i = 0
        func isPos(_ t: String) -> Bool { posWords.contains(t.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".:"))) }
        func leadingInt(_ t: String) -> Int? { let d = t.prefix { $0.isNumber }; return d.isEmpty ? nil : Int(d) }
        if !isPos(tokens[0]) && leadingInt(tokens[0]) == nil {
            // The headword, with its homonym number glued on ("lie2") or as the next token ("lay 3 adj 1", "Muse 1").
            let t = tokens[0]; i = 1
            let trailing = String(t.reversed().prefix { $0.isNumber }.reversed())
            if !trailing.isEmpty, trailing.count < t.count { ref.homonym = Int(trailing) }
            else if i < tokens.count, let h = leadingInt(tokens[i]), i + 1 >= tokens.count || isPos(tokens[i + 1]) { ref.homonym = h; i += 1 }
        }
        if i < tokens.count, isPos(tokens[i]) { ref.pos = tokens[i].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".:")); i += 1 }
        if i < tokens.count, let n = leadingInt(tokens[i]) { ref.n = n }
        if ref.pos == nil, !hint.isEmpty {
            for (k, v) in [("명사", "n"), ("타동사", "vt"), ("자동사", "vi"), ("동사", "v"), ("형용사", "adj"), ("부사", "adv"), ("감탄사", "int"), ("전치사", "prep"),
                           ("접속사", "conj"), ("대명사", "pron")] where hint.contains(k) { ref.pos = v; break }
        }
        return ref
    }
}

/// A sense of the Korean–English entry on screen, as the entry's own page reports it.
public struct KESenseKey: Sendable, Hashable {
    public var pos: Int
    public var posLabel: String
    public var n: Int
    public init(pos: Int, posLabel: String, n: Int) { self.pos = pos; self.posLabel = posLabel; self.n = n }
}

public enum KEMapResolver {
    /// Whether a Korean–English part-of-speech label ("명사", "타동사", "자동사", "vt") is what `abbr` ("n", "vt", …) names.
    static func matches(label: String, abbr: String) -> Bool {
        let l = label.lowercased()
        switch abbr {
        case "n", "noun": return (l.contains("명사") && !l.contains("대명사") && !l.contains("동사")) || ["n", "n."].contains(l) || l.hasPrefix("noun")
        case "vt": return l.contains("타동사") || l.hasPrefix("vt") || (l.contains("동사") && !l.contains("자동사") && !l.contains("타동사"))
        case "vi": return l.contains("자동사") || l.hasPrefix("vi") || (l.contains("동사") && !l.contains("자동사") && !l.contains("타동사"))
        case "v": return l.contains("동사") || l.hasPrefix("v")
        case "adj": return l.contains("형용사") || l.hasPrefix("adj")
        case "adv": return l.contains("부사") || l.hasPrefix("adv")
        case "prep": return l.contains("전치사") || l.hasPrefix("prep")
        case "conj": return l.contains("접속사") || l.hasPrefix("conj")
        case "int", "interj": return l.contains("감탄사") || l.hasPrefix("int")
        case "pron": return l.contains("대명사") || l.hasPrefix("pron")
        case "aux": return l.contains("조동사") || l.hasPrefix("aux")
        default: return l.contains(abbr)
        }
    }

    /// The senses of the entry on screen that a `ke_map` item points at (none when it points at a phrase, another homonym,
    /// or a sense the entry does not have). Only a part of speech: that part's first sense.
    public static func resolve(_ ref: KEMapRef, in senses: [KESenseKey], recordHomonym: Int?) -> [KESenseKey] {
        if ref.isIdiom { return [] }
        if let h = ref.homonym, let r = recordHomonym, h != r { return [] }
        var pool = senses
        if let pos = ref.pos {
            pool = pool.filter { matches(label: $0.posLabel, abbr: pos) }
            // One part-of-speech section: when "vt" and "vi" share a "동사" section the label match above already allows both.
        }
        guard !pool.isEmpty else { return [] }
        if let n = ref.n { return pool.filter { $0.n == n } }
        return ref.pos != nil || ref.homonym != nil ? [pool[0]] : []
    }

    /// All senses a refined sense maps from, de-duplicated, in entry order.
    public static func resolve(_ refs: [String], in senses: [KESenseKey], recordHomonym: Int?) -> [KESenseKey] {
        var out: [KESenseKey] = []
        for r in refs { for k in resolve(KEMapRef.parse(r), in: senses, recordHomonym: recordHomonym) where !out.contains(k) { out.append(k) } }
        return out.sorted { ($0.pos, $0.n) < ($1.pos, $1.n) }
    }

    /// The Korean–English homonym a refined sense maps into, when its ke_map names one ("lie2 vi 3" → 2).
    public static func homonym(of refs: [String]) -> Int? {
        refs.compactMap { KEMapRef.parse($0).homonym }.first
    }
}

// MARK: Digest and diff since the last review

/// What the refined file looked like when the owner last settled a verdict: per sense its gloss and pattern (the rewrite's own
/// words) and a short hash of each example. Examples are hashed, not kept: they quote the dictionaries.
public struct ReviewDigest: Sendable, Equatable, Codable {
    public struct Sense: Sendable, Equatable, Codable {
        public var gloss: String
        public var pattern: String
        public var examples: [String]
    }
    public var senses: [String: Sense]
    public var droppedCount: Int

    public init(senses: [String: Sense] = [:], droppedCount: Int = 0) { self.senses = senses; self.droppedCount = droppedCount }

    public init(_ entry: RefinedEntry) {
        var m: [String: Sense] = [:]
        for (id, _, s) in entry.allSenses {
            m[id] = Sense(gloss: s.gloss, pattern: s.pattern, examples: s.examples.map { Self.exampleHash($0) })
        }
        self.init(senses: m, droppedCount: entry.sections.reduce(0) { $0 + $1.dropped.count })
    }

    static func exampleHash(_ e: RefinedEntry.Example) -> String {
        RefinedFileInfo.hash(of: Data((e.en.lowercased().split(separator: " ").joined(separator: " ") + "|" + e.ko).utf8))
    }

    public var json: String {
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        return (try? String(data: enc.encode(self), encoding: .utf8)) ?? "{}"
    }
    public static func decode(_ json: String) -> ReviewDigest? { try? JSONDecoder().decode(ReviewDigest.self, from: Data(json.utf8)) }
}

/// What changed in one sense since the owner's last review.
public struct SenseChange: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case added, changed }
    public var id: String
    public var kind: Kind
    public var glossBefore: String?
    public var patternBefore: String?
    /// Indexes (in the current sense) of examples that were not there at the review.
    public var examplesAdded: [Int]
    public var examplesRemoved: Int

    public var isEmpty: Bool { kind == .changed && glossBefore == nil && patternBefore == nil && examplesAdded.isEmpty && examplesRemoved == 0 }
    /// "gloss, pattern, +2 examples, −1 example": a one-line summary.
    public var summary: String {
        if kind == .added { return "new sense" }
        var p: [String] = []
        if glossBefore != nil { p.append("gloss") }
        if patternBefore != nil { p.append("pattern") }
        if !examplesAdded.isEmpty { p.append("+\(examplesAdded.count) example\(examplesAdded.count == 1 ? "" : "s")") }
        if examplesRemoved > 0 { p.append("−\(examplesRemoved) example\(examplesRemoved == 1 ? "" : "s")") }
        return p.joined(separator: ", ")
    }
}

public struct RefinedDiff: Sendable, Equatable {
    public var changes: [String: SenseChange]
    /// Senses that were there at the review and are gone (id → the gloss then).
    public var removed: [String: String]
    public var droppedBefore: Int
    public var droppedNow: Int

    public var isEmpty: Bool { changes.isEmpty && removed.isEmpty }
    public var changedCount: Int { changes.count + removed.count }

    public static func compute(old: ReviewDigest, new entry: RefinedEntry) -> RefinedDiff {
        var changes: [String: SenseChange] = [:]
        var seen = Set<String>()
        for (id, _, s) in entry.allSenses {
            seen.insert(id)
            guard let o = old.senses[id] else {
                changes[id] = SenseChange(id: id, kind: .added, glossBefore: nil, patternBefore: nil, examplesAdded: Array(s.examples.indices), examplesRemoved: 0)
                continue
            }
            let hashes = s.examples.map { ReviewDigest.exampleHash($0) }
            let added = hashes.indices.filter { !o.examples.contains(hashes[$0]) }
            let removed = o.examples.filter { !hashes.contains($0) }.count
            let c = SenseChange(id: id, kind: .changed, glossBefore: o.gloss == s.gloss ? nil : o.gloss,
                                patternBefore: o.pattern == s.pattern ? nil : o.pattern, examplesAdded: added, examplesRemoved: removed)
            if !c.isEmpty { changes[id] = c }
        }
        let gone = old.senses.filter { !seen.contains($0.key) }.mapValues(\.gloss)
        return RefinedDiff(changes: changes, removed: gone, droppedBefore: old.droppedCount, droppedNow: entry.sections.reduce(0) { $0 + $1.dropped.count })
    }
}

// MARK: Feedback file

/// The owner's review of one word as it is exported.
public struct EntryReview: Sendable, Equatable {
    public var word: String
    public var verdict: ReviewStatus = .notReviewed
    public var comment = ""
    public var senses: [String: SenseNote] = [:]
    public var updated: Date? = nil

    public struct SenseNote: Sendable, Equatable {
        public var tags: [String] = []
        public var comment = ""
        public var versionHash = ""
        public var updated: Date? = nil
        public var isEmpty: Bool { tags.isEmpty && comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        public init(tags: [String] = [], comment: String = "", versionHash: String = "", updated: Date? = nil) {
            self.tags = tags; self.comment = comment; self.versionHash = versionHash; self.updated = updated
        }
    }
    public init(word: String) { self.word = word }
}

public enum FeedbackExport {
    /// `<refined folder>/../feedback`
    public static func folder(forRefined refined: URL) -> URL {
        refined.standardizedFileURL.deletingLastPathComponent().appendingPathComponent("feedback", isDirectory: true)
    }

    static func fileName(for word: String) -> String? {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty, !key.contains("/"), !key.contains(".."), key.count <= 80 else { return nil }
        return key + ".json"
    }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]
        return f.string(from: d)
    }

    /// The feedback file's content: owner text, sense ids and ke_map refs, and the refined version it refers to. No dictionary text.
    public static func json(review: EntryReview, entry: RefinedEntry, info: RefinedFileInfo) -> Data {
        var senses: [[String: Any]] = []
        for (id, section, sense) in entry.allSenses {
            guard let note = review.senses[id], !note.isEmpty else { continue }
            var d: [String: Any] = ["id": id, "homograph": section.homograph, "pos": section.pos, "n": sense.n, "ke_map": sense.keMap,
                                    "tags": note.tags, "comment": note.comment,
                                    "refined_version": note.versionHash.isEmpty ? info.hash : note.versionHash]
            if let u = note.updated { d["updated_at"] = iso(u) }
            senses.append(d)
        }
        var obj: [String: Any] = [
            "schema": "macdict-feedback-1", "word": entry.word,
            "refined_version": ["hash": info.hash, "spec_version": info.specVersion, "file_modified": iso(info.modified)],
            "entry_comment": review.comment, "senses": senses,
        ]
        if info.isAuto { obj["round"] = "auto" }
        obj["verdict"] = review.verdict.exportName ?? NSNull()
        if let u = review.updated { obj["updated_at"] = iso(u) }
        return (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// Writes `<folder>/<word>.json` atomically. Nothing is written for a word with no verdict, tags or comments.
    @discardableResult
    public static func write(review: EntryReview, entry: RefinedEntry, info: RefinedFileInfo, to folder: URL) throws -> URL? {
        guard let name = fileName(for: entry.word) else { return nil }
        let empty = review.verdict == .notReviewed && review.comment.isEmpty && review.senses.values.allSatisfy(\.isEmpty)
        let url = folder.appendingPathComponent(name)
        // Emptied out again: an old file is rewritten empty (so local readers never see stale notes); with none, nothing is written.
        if empty && !FileManager.default.fileExists(atPath: url.path) { return nil }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try json(review: review, entry: entry, info: info).write(to: url, options: .atomic)
        return url
    }
}

// MARK: Review center

/// What Compare shows for one word.
public struct ReviewContext: Sendable, Equatable {
    public var entry: RefinedEntry
    public var info: RefinedFileInfo
    public var review: EntryReview
    /// The refined file differs from the one the owner last reviewed.
    public var updatedSinceReview: Bool
    public var lastReviewed: Date?
    public var diff: RefinedDiff?
}

/// The review state of the refined words: reads the refined folder, keeps the owner's feedback in the local store and writes
/// the feedback files. One instance per window; its reads are cheap (a stat per cached file).
public final class ReviewCenter: @unchecked Sendable {
    public let store: PageStore?
    public private(set) var library: RefinedLibrary
    /// Where feedback files go; nil = none (no refined folder).
    public private(set) var feedbackFolder: URL?
    private let lock = NSLock()
    private var cache: [String: (entry: RefinedEntry, info: RefinedFileInfo, stamp: String)] = [:]
    public private(set) var lastExportError: String?

    public init(store: PageStore?, library: RefinedLibrary, feedbackFolder: URL? = nil) {
        self.store = store; self.library = library
        self.feedbackFolder = feedbackFolder ?? library.folder.map { FeedbackExport.folder(forRefined: $0) }
    }

    public func use(library: RefinedLibrary, feedbackFolder: URL? = nil) {
        lock.lock(); defer { lock.unlock() }
        self.library = library
        self.feedbackFolder = feedbackFolder ?? library.folder.map { FeedbackExport.folder(forRefined: $0) }
        cache = [:]
    }

    private static func key(_ word: String) -> String { word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// The refined entry and its file version (cached until the file's size or modified time changes).
    public func loaded(_ word: String) -> (entry: RefinedEntry, info: RefinedFileInfo)? {
        let k = Self.key(word)
        guard let url = library.fileURL(for: k) else { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard let size = attrs?[.size] as? Int, let mod = attrs?[.modificationDate] as? Date else { return nil }
        let stamp = "\(size)|\(mod.timeIntervalSince1970)"
        lock.lock()
        if let c = cache[k], c.stamp == stamp { lock.unlock(); return (c.entry, c.info) }
        lock.unlock()
        guard let data = try? Data(contentsOf: url), let entry = RefinedEntry.parse(data) else { return nil }
        let info = RefinedLibrary.info(word: k, data: data, url: url)
        lock.lock(); cache[k] = (entry, info, stamp); lock.unlock()
        return (entry, info)
    }

    /// The navigator's rows: every refined word with its round and the owner's status.
    public func rows() -> [ReviewRow] {
        let reviews = Dictionary(uniqueKeysWithValues: ((try? store?.allReviews()) ?? []).map { ($0.word, $0) })
        return library.words.compactMap { w -> ReviewRow? in
            guard let l = loaded(w) else { return nil }
            let r = reviews[w]
            let updated = r.map { !$0.baseHash.isEmpty && $0.baseHash != l.info.hash } ?? false
            let notes = ((try? store?.senseFeedback(for: w)) ?? []).contains { !$0.isEmpty }
            return ReviewRow(word: w, roundLabel: l.info.roundLabel, status: r?.verdict ?? .notReviewed, updatedSinceReview: updated, hasNotes: notes)
        }
    }

    /// Everything Compare needs for one word; nil when the word has no refined file.
    public func context(for word: String) -> ReviewContext? {
        let w = Self.key(word)
        guard let l = loaded(w) else { return nil }
        let stored = try? store?.review(for: w)
        var review = EntryReview(word: w)
        if let stored { review.verdict = stored.verdict; review.comment = stored.comment; review.updated = stored.updated }
        for f in (try? store?.senseFeedback(for: w)) ?? [] {
            review.senses[f.senseID] = EntryReview.SenseNote(tags: f.tags, comment: f.comment, versionHash: f.versionHash, updated: f.updated)
        }
        var diff: RefinedDiff?
        var updated = false
        if let stored, !stored.baseHash.isEmpty, stored.baseHash != l.info.hash {
            updated = true
            if let d = ReviewDigest.decode(stored.digest) { diff = RefinedDiff.compute(old: d, new: l.entry) }
        }
        return ReviewContext(entry: l.entry, info: l.info, review: review, updatedSinceReview: updated, lastReviewed: stored?.reviewed, diff: diff)
    }

    // MARK: Saving (instant: the store first, then the feedback file)

    private func current(_ word: String) -> StoredReviewBox? {
        guard let l = loaded(word) else { return nil }
        let w = Self.key(word)
        let stored = (try? store?.review(for: w)) ?? PageStore.StoredReview(word: w)
        return StoredReviewBox(stored: stored, entry: l.entry, info: l.info)
    }

    private struct StoredReviewBox { var stored: PageStore.StoredReview; var entry: RefinedEntry; var info: RefinedFileInfo }

    /// The first time the owner touches a word there is no baseline yet: the file as it is now becomes the one reviewed.
    private func ensureBaseline(_ b: inout StoredReviewBox) {
        if b.stored.baseHash.isEmpty { setBaseline(&b) }
    }

    private func setBaseline(_ b: inout StoredReviewBox) {
        b.stored.baseHash = b.info.hash; b.stored.baseSpec = b.info.specVersion; b.stored.baseModified = b.info.modified
        b.stored.digest = ReviewDigest(b.entry).json
        b.stored.reviewed = Date()
    }

    @discardableResult
    public func setVerdict(_ verdict: ReviewStatus, word: String) -> Bool {
        guard var b = current(word) else { return false }
        b.stored.verdict = verdict
        b.stored.updated = Date()
        // A verdict settles the review of this version of the file: later changes are measured from here.
        if verdict != .notReviewed { setBaseline(&b) } else { ensureBaseline(&b) }
        return commit(b)
    }

    @discardableResult
    public func setEntryComment(_ text: String, word: String) -> Bool {
        guard var b = current(word) else { return false }
        ensureBaseline(&b)
        b.stored.comment = text
        b.stored.updated = Date()
        return commit(b)
    }

    @discardableResult
    public func toggleTag(_ tag: FeedbackTag, senseID: String, word: String) -> Bool {
        updateSense(word: word, senseID: senseID) { n in
            if let i = n.tags.firstIndex(of: tag.rawValue) { n.tags.remove(at: i) } else { n.tags.append(tag.rawValue) }
        }
    }

    @discardableResult
    public func setSenseComment(_ text: String, senseID: String, word: String) -> Bool {
        updateSense(word: word, senseID: senseID) { $0.comment = text }
    }

    private func updateSense(word: String, senseID: String, _ change: (inout EntryReview.SenseNote) -> Void) -> Bool {
        guard var b = current(word), b.entry.allSenses.contains(where: { $0.id == senseID }) else { return false }
        let w = Self.key(word)
        ensureBaseline(&b)
        var note = EntryReview.SenseNote()
        if let f = ((try? store?.senseFeedback(for: w)) ?? []).first(where: { $0.senseID == senseID }) {
            note = EntryReview.SenseNote(tags: f.tags, comment: f.comment, versionHash: f.versionHash, updated: f.updated)
        }
        change(&note)
        let saved = PageStore.StoredSenseFeedback(word: w, senseID: senseID, tags: note.tags, comment: note.comment, versionHash: b.info.hash)
        do { try store?.saveSenseFeedback(saved) } catch { lastExportError = "\(error)"; return false }
        b.stored.updated = Date()
        return commit(b)
    }

    private func commit(_ b: StoredReviewBox) -> Bool {
        do { try store?.saveReview(b.stored) } catch { lastExportError = "\(error)"; return false }
        export(word: b.stored.word)
        return true
    }

    /// Writes `<refined folder>/../feedback/<word>.json` from what the store holds. A failure is remembered, never fatal:
    /// the owner's words are already safe in the store.
    @discardableResult
    public func export(word: String) -> URL? {
        let w = Self.key(word)
        guard let folder = feedbackFolder, let ctx = context(for: w) else { return nil }
        do {
            lastExportError = nil
            return try FeedbackExport.write(review: ctx.review, entry: ctx.entry, info: ctx.info, to: folder)
        } catch {
            lastExportError = "\(error)"
            return nil
        }
    }
}
