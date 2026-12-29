import Foundation

public enum AnkiError: Error, Equatable, CustomStringConvertible {
    /// Nothing listening on the port: Anki is closed, or AnkiConnect is not installed.
    case unreachable
    /// AnkiConnect answered with an error string ("cannot create note because it is a duplicate").
    case anki(String)
    case badResponse
    public var description: String {
        switch self {
        case .unreachable: "Anki isn't reachable (is it open, with AnkiConnect installed?)"
        case .anki(let m): m
        case .badResponse: "AnkiConnect sent an answer MacDict can't read"
        }
    }
}

/// A transport for AnkiConnect requests, so tests can use a mock server or a stub.
public protocol AnkiTransport: Sendable {
    func post(_ body: Data, to url: URL) async throws -> Data
}

public struct URLSessionAnkiTransport: AnkiTransport {
    public init() {}
    public func post(_ body: Data, to url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            return data
        } catch {
            throw AnkiError.unreachable
        }
    }
}

/// Minimal AnkiConnect (v6) client: only what Send to Anki needs.
public struct AnkiConnect: Sendable {
    public var endpoint: URL
    public var transport: any AnkiTransport

    public init(endpoint: URL = URL(string: "http://127.0.0.1:8765")!, transport: any AnkiTransport = URLSessionAnkiTransport()) {
        self.endpoint = endpoint
        self.transport = transport
    }

    /// Sends `{action, version: 6, params}` and returns `result` (throws on `error`).
    public func call(_ action: String, _ params: [String: Any] = [:]) async throws -> Any {
        var payload: [String: Any] = ["action": action, "version": 6]
        if !params.isEmpty { payload["params"] = params }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await transport.post(body, to: endpoint)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AnkiError.badResponse }
        if let err = obj["error"] as? String, !err.isEmpty { throw AnkiError.anki(err) }
        return obj["result"] ?? NSNull()
    }

    public func version() async throws -> Int {
        guard let v = try await call("version") as? Int else { throw AnkiError.badResponse }
        return v
    }

    public func deckNames() async throws -> [String] {
        guard let v = try await call("deckNames") as? [String] else { throw AnkiError.badResponse }
        return v
    }

    public func modelFieldNames(_ model: String) async throws -> [String] {
        guard let v = try await call("modelFieldNames", ["modelName": model]) as? [String] else { throw AnkiError.badResponse }
        return v
    }

    /// Only for the throwaway test deck; MacDict never creates decks in normal use.
    public func createDeck(_ name: String) async throws {
        _ = try await call("createDeck", ["deck": name])
    }

    /// Note ids matching an Anki search (read-only).
    public func findNotes(_ query: String) async throws -> [Int64] {
        guard let r = try await call("findNotes", ["query": query]) as? [Any] else { throw AnkiError.badResponse }
        return r.compactMap { ($0 as? NSNumber)?.int64Value }
    }

    /// Anki search text for one term, quoted, with Anki's special characters escaped.
    static func quoted(_ s: String) -> String {
        var e = ""
        for ch in s {
            if "\\\"*_".contains(ch) { e.append("\\") }
            e.append(ch)
        }
        return "\"" + e + "\""
    }

    /// The Anki search for the one note of `direction` that MacDict added for the card with `uid`: the note type, the
    /// card's own `macdict::id::<uid>` tag, and the production tag present (production) or absent (recognition).
    /// Never the deck: the card's Deck field, the default deck in Settings, or the note itself (moved in Anki) can
    /// change between a timed-out send and its retry, and the retry must still find the note instead of adding a
    /// second one. Never the front text either: two cards can share a front, and a note is only ever taken for a
    /// card when it carries that card's own id.
    public static func ownNoteQuery(model: String, uid: String, production: Bool, productionTag: String) -> String {
        [quoted("note:" + model), quoted("tag:" + CardMapping.idTag(uid)),
         (production ? "" : "-") + quoted("tag:" + productionTag)].joined(separator: " ")
    }

    /// Every note carrying the card's own id tag, whatever its deck, note type or direction.
    public static func idTagQuery(uid: String) -> String { quoted("tag:" + CardMapping.idTag(uid)) }

    /// Replaces the fields of a note MacDict added earlier (explicit Update in Anki). Scheduling and review history stay.
    public func updateNoteFields(id: Int64, fields: [String: String]) async throws {
        _ = try await call("updateNoteFields", ["note": ["id": id, "fields": fields] as [String: Any]])
    }

    public func addNote(_ note: AnkiNote) async throws -> Int64 {
        let r = try await call("addNote", ["note": note.json])
        if let id = r as? Int64 { return id }
        if let id = r as? Int { return Int64(id) }
        if let n = r as? NSNumber { return n.int64Value }
        throw AnkiError.badResponse
    }
}

/// Explicit Send to Anki: maps a card, checks the note type's fields, adds the notes, and records
/// the outcome on the card. If Anki is unreachable the card is marked waiting and goes out on a
/// later send (`flushWaiting`), never silently. Each direction's note id is kept on its own, so a retry
/// adds only the direction still missing and a card already in Anki is never marked "not sent".
public struct AnkiSender: Sendable {
    public var client: AnkiConnect
    public var config: AnkiConfig

    public init(client: AnkiConnect, config: AnkiConfig) {
        self.client = client
        self.config = config
    }

    public enum Outcome: Equatable, Sendable {
        case sent(noteIDs: [Int64])
        case waiting
        case failed(String)
    }

    /// What one send did: the outcome, plus the note id of every direction added in this attempt
    /// (also when a later direction failed or Anki went away in between).
    public struct Attempt: Equatable, Sendable {
        public var outcome: Outcome
        public var recognitionNoteID: Int64?
        public var productionNoteID: Int64?
        /// More notes in Anki carrying this card's own id tag for a direction the card asks for than the one kept
        /// (true duplicates: orphans from older builds). Reported, never deleted.
        public var extraNoteIDs: [Int64] = []
        /// Notes in Anki carrying this card's id tag for a direction the card now has off (the owner's own notes from
        /// before that direction was turned off, or a timed-out send of it). Left as they are, reported, never deleted.
        public var offRecognitionNoteIDs: [Int64] = []
        public var offProductionNoteIDs: [Int64] = []
        public init(outcome: Outcome, recognitionNoteID: Int64? = nil, productionNoteID: Int64? = nil, extraNoteIDs: [Int64] = [],
                    offRecognitionNoteIDs: [Int64] = [], offProductionNoteIDs: [Int64] = []) {
            self.outcome = outcome; self.recognitionNoteID = recognitionNoteID; self.productionNoteID = productionNoteID; self.extraNoteIDs = extraNoteIDs
            self.offRecognitionNoteIDs = offRecognitionNoteIDs; self.offProductionNoteIDs = offProductionNoteIDs
        }
    }

    /// Fields the note type has but the config names wrongly: a clear message instead of a vague Anki error.
    public func checkFields() async throws -> String? {
        let fields = try await client.modelFieldNames(config.modelName)
        let wanted = [config.frontField, config.backField] + (config.categoryField.isEmpty ? [] : [config.categoryField])
        let missing = wanted.filter { !fields.contains($0) }
        return missing.isEmpty ? nil : "Note type \(config.modelName) has no field \(missing.joined(separator: ", ")) (it has \(fields.joined(separator: ", ")))."
    }

    public func send(_ card: PageCard, header: CardMapping.Header = .init()) async -> Outcome {
        await attempt(card, header: header).outcome
    }

    /// Adds the directions of `card` that have no Anki note yet. Sends are idempotent: before every addNote the
    /// card's own note is looked up by its `macdict::id::<uid>` tag (and the direction tag); when Anki already has
    /// it (an earlier send timed out after Anki took the note, possibly before an edit or an app relaunch) that note
    /// is rewritten with the current text and its id recorded, and nothing is added. Sends of one card run one at a time.
    public func attempt(_ card: PageCard, header: CardMapping.Header = .init()) async -> Attempt {
        guard card.recognition || card.production else { return Attempt(outcome: .failed("Choose recognition, production or both.")) }
        if card.isFullyInAnki { return Attempt(outcome: .sent(noteIDs: card.ankiNoteIDs), recognitionNoteID: card.recognitionNoteID, productionNoteID: card.productionNoteID) }
        let key = card.uid.isEmpty ? "card-\(card.id)" : card.uid
        await CardSendGate.shared.acquire(key)
        let result = await attemptOnce(card, header: header)
        await CardSendGate.shared.release(key)
        return result
    }

    private func attemptOnce(_ card: PageCard, header: CardMapping.Header) async -> Attempt {
        var c = card
        // Only the directions still missing: a retry never re-adds a note already in Anki.
        var pending = c
        pending.recognition = c.recognition && c.recognitionNoteID == nil
        pending.production = c.production && c.productionNoteID == nil
        var added = Attempt(outcome: .waiting)
        do {
            if let problem = try await checkFields() { return Attempt(outcome: .failed(problem)) }
            if pending.recognition, let n = CardMapping.notes(for: onlyRecognition(pending), header: header, config: config).first {
                let r = try await add(n, for: c, production: false)
                c.recognitionNoteID = r.id; added.recognitionNoteID = r.id; added.extraNoteIDs += r.extras
            }
            if pending.production, let n = CardMapping.notes(for: onlyProduction(pending), header: header, config: config).first {
                let r = try await add(n, for: c, production: true)
                c.productionNoteID = r.id; added.productionNoteID = r.id; added.extraNoteIDs += r.extras
            }
            added.outcome = .sent(noteIDs: c.ankiNoteIDs)
            let u = await untracked(by: c, plus: added.extraNoteIDs)
            added.extraNoteIDs = u.extra; added.offRecognitionNoteIDs = u.offRecognition; added.offProductionNoteIDs = u.offProduction
        } catch AnkiError.unreachable {
            added.outcome = .waiting
        } catch {
            added.outcome = .failed("\(error)")
        }
        return added
    }

    /// This card's own note(s) of one direction already in Anki, oldest first (Anki note ids are creation times).
    private func ownNotes(_ n: AnkiNote, for card: PageCard, production: Bool) async throws -> [Int64] {
        guard !card.uid.isEmpty else { return [] }
        let q = AnkiConnect.ownNoteQuery(model: n.model, uid: card.uid, production: production, productionTag: config.productionTag)
        let other = production ? card.recognitionNoteID : card.productionNoteID
        return try await client.findNotes(q).filter { $0 != other }.sorted()
    }

    /// After a send: every note in Anki carrying the card's id tag that the card doesn't track, merged with `known`,
    /// split by direction: a note of a direction the card asks for is a true duplicate (orphans from older builds);
    /// a note of a direction the card now has off is the owner's earlier note (or a timed-out send) for that direction.
    /// Only reported, never deleted. A failed listing reports what is already known and doesn't fail the send.
    private func untracked(by card: PageCard, plus known: [Int64]) async -> (extra: [Int64], offRecognition: [Int64], offProduction: [Int64]) {
        guard !card.uid.isEmpty, let all = try? await client.findNotes(AnkiConnect.idTagQuery(uid: card.uid)) else { return (known, [], []) }
        let tracked = Set([card.recognitionNoteID, card.productionNoteID].compactMap { $0 })
        let rest = Set(known).union(all).subtracting(tracked).sorted()
        guard !rest.isEmpty else { return ([], [], []) }
        // Which of them are production notes (the production tag); unknown → all count as duplicates, as before.
        let prodQuery = AnkiConnect.idTagQuery(uid: card.uid) + " " + AnkiConnect.quoted("tag:" + config.productionTag)
        guard let production = try? await client.findNotes(prodQuery).reduce(into: Set<Int64>(), { $0.insert($1) }) else { return (rest, [], []) }
        var r: (extra: [Int64], offRecognition: [Int64], offProduction: [Int64]) = ([], [], [])
        for id in rest {
            if production.contains(id) {
                if card.production { r.extra.append(id) } else { r.offProduction.append(id) }
            } else {
                if card.recognition { r.extra.append(id) } else { r.offRecognition.append(id) }
            }
        }
        return r
    }

    /// Keeps the oldest of the card's own notes, rewrites it with the note being sent now (scheduling and reviews
    /// stay) and returns it with the extra ones, which are only reported, never deleted.
    private func reuse(_ mine: [Int64], with n: AnkiNote) async throws -> (id: Int64, extras: [Int64])? {
        guard let keep = mine.first else { return nil }
        try await client.updateNoteFields(id: keep, fields: n.fields)
        return (keep, Array(mine.dropFirst()))
    }

    /// The card's own note when Anki has one (rewritten), else addNote. A "duplicate" refusal is checked again for
    /// the card's own note (a send from elsewhere got in between); only a note carrying this card's own id tag counts,
    /// so a note from another card with the same front, one the owner wrote, or one from a build before card ids is
    /// never taken (the card stays "not sent", with a reason).
    private func add(_ n: AnkiNote, for card: PageCard, production: Bool) async throws -> (id: Int64, extras: [Int64]) {
        if let r = try await reuse(try await ownNotes(n, for: card, production: production), with: n) { return r }
        do {
            return (try await client.addNote(n), [])
        } catch AnkiError.anki(let m) where m.lowercased().contains("duplicate") {
            if let mine = try? await ownNotes(n, for: card, production: production), let r = try await reuse(mine, with: n) { return r }
            // The clashing front is this note's own first field (for production: the definition/context side).
            let front = (n.fields[config.frontField] ?? "")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
            throw AnkiError.anki("\(m): \(n.deck) already has a \(production ? "production" : "recognition") note with the front “\(front)” that this card didn't add (another card, or one written in Anki). Change this card's \(production ? "definition or context" : "front"), or edit that note in Anki.")
        }
    }

    /// What the owner is told when Anki holds more than one note for a card (left over from an older build's retry):
    /// the oldest is kept and updated, the others are left in Anki for the owner to remove.
    public static func extraNotesMessage(_ ids: [Int64], uid: String) -> String {
        guard !ids.isEmpty else { return "" }
        let list = ids.map(String.init).joined(separator: ", ")
        let what = ids.count == 1 ? "1 extra note" : "\(ids.count) extra notes"
        return "Anki has \(what) for this card from an earlier send (note id \(list)). MacDict kept the oldest note, updated it, and deleted nothing; to tidy up, search Anki for tag:\(CardMapping.idTag(uid)) and delete the extra."
    }

    /// What the owner is told when Anki holds this card's note(s) for a direction the card now has off: the owner's own
    /// note (maybe with review history), which MacDict neither updated nor deletes.
    public static func offDirectionNotesMessage(_ ids: [Int64], production: Bool) -> String {
        guard !ids.isEmpty else { return "" }
        let dir = production ? "production" : "recognition"
        let list = ids.map(String.init).joined(separator: ", ")
        let one = ids.count == 1
        let what = one ? "this card's \(dir) note (id \(list))" : "\(ids.count) \(dir) notes for this card (ids \(list))"
        let it = one ? "it" : "them"
        return "Anki still has \(what) from before you turned that direction off. MacDict leaves \(it) as is; turn \(dir) back on to update \(it), or remove \(it) in Anki if you don't want \(it)."
    }

    /// Every notice about notes in Anki the card doesn't track (true duplicates, then off-direction notes), "" if none.
    public static func untrackedNotesMessage(extra: [Int64], offRecognition: [Int64], offProduction: [Int64], uid: String) -> String {
        [extraNotesMessage(extra, uid: uid), offDirectionNotesMessage(offRecognition, production: false),
         offDirectionNotesMessage(offProduction, production: true)].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Update in Anki: rewrites the fields of every note this card already has, from the card as it is now.
    /// Adds nothing; a direction without a note is left to Send to Anki.
    public func update(_ card: PageCard, header: CardMapping.Header = .init()) async -> Outcome {
        guard card.recognitionNoteID != nil || card.productionNoteID != nil else { return .failed("This card isn't in Anki yet; use Send to Anki.") }
        do {
            if let problem = try await checkFields() { return .failed(problem) }
            if let id = card.recognitionNoteID, let n = CardMapping.notes(for: onlyRecognition(card), header: header, config: config).first {
                try await client.updateNoteFields(id: id, fields: n.fields)
            }
            if let id = card.productionNoteID, let n = CardMapping.notes(for: onlyProduction(card), header: header, config: config).first {
                try await client.updateNoteFields(id: id, fields: n.fields)
            }
            return .sent(noteIDs: card.ankiNoteIDs)
        } catch AnkiError.unreachable {
            return .waiting
        } catch {
            return .failed("\(error)")
        }
    }

    /// Records an update: on success the sent fingerprint becomes the text that went out (`card`), so the card no
    /// longer shows "edited since sent" unless it was edited again meanwhile. Status and note ids are untouched.
    @discardableResult
    public static func recordUpdate(_ outcome: Outcome, on card: PageCard, in store: PageStore) throws -> PageCard? {
        guard let now = try store.card(id: card.id) else { return nil }
        switch outcome {
        case .sent:
            return try store.updateSendState(id: now.id, status: now.status, recognitionNoteID: now.recognitionNoteID, productionNoteID: now.productionNoteID,
                                             lastError: "", sentAt: Date(), sentFingerprint: card.contentFingerprint)
        case .waiting:
            return try store.updateSendState(id: now.id, status: now.status, recognitionNoteID: now.recognitionNoteID, productionNoteID: now.productionNoteID,
                                             lastError: "Anki wasn't reachable, so it still has the earlier version.", sentAt: now.sentAt)
        case .failed(let m):
            return try store.updateSendState(id: now.id, status: now.status, recognitionNoteID: now.recognitionNoteID, productionNoteID: now.productionNoteID,
                                             lastError: m, sentAt: now.sentAt)
        }
    }

    private func onlyRecognition(_ c: PageCard) -> PageCard { var x = c; x.production = false; x.recognition = true; return x }
    private func onlyProduction(_ c: PageCard) -> PageCard { var x = c; x.recognition = false; x.production = true; return x }

    /// Applies an attempt to the card as it is stored now (re-read, not the copy the send started with):
    /// only the Anki columns change, note ids are merged, and a card whose every direction is in Anki stays
    /// sent even if a later, overlapping send was refused as a duplicate. Returns nil if the card was deleted.
    @discardableResult
    public static func record(_ attempt: Attempt, on card: PageCard, in store: PageStore) throws -> PageCard? {
        guard var now = try store.card(id: card.id) else { return nil }
        // A note id is attached only to a direction the card (as saved now) still asks for. A note added for a direction
        // the owner turned off during the send stays in Anki untouched and is reported like any off-direction note.
        var offRecognition = attempt.offRecognitionNoteIDs, offProduction = attempt.offProductionNoteIDs
        var attached = false
        if now.recognition {
            now.recognitionNoteID = attempt.recognitionNoteID ?? now.recognitionNoteID ?? card.recognitionNoteID
            attached = attached || attempt.recognitionNoteID != nil
        } else if let id = attempt.recognitionNoteID, id != now.recognitionNoteID, !offRecognition.contains(id) {
            offRecognition.append(id)
        }
        if now.production {
            now.productionNoteID = attempt.productionNoteID ?? now.productionNoteID ?? card.productionNoteID
            attached = attached || attempt.productionNoteID != nil
        } else if let id = attempt.productionNoteID, id != now.productionNoteID, !offProduction.contains(id) {
            offProduction.append(id)
        }
        let status: PageCard.Status
        var error = ""
        var sentAt = now.sentAt
        var missing = ""
        if now.isFullyInAnki {
            status = .sent
            if sentAt == nil { sentAt = Date() }
        } else {
            switch attempt.outcome {
            case .sent:
                // The card was saved with other directions during the send: one it asks for now has no note yet. It stays
                // unsent (draft, as saveCard leaves a newly ticked direction) so Send to Anki adds the rest.
                status = .draft
                if now.recognitionNoteID != nil || now.productionNoteID != nil { sentAt = sentAt ?? Date() }
                let dirs = [now.recognition && now.recognitionNoteID == nil ? "recognition" : nil,
                            now.production && now.productionNoteID == nil ? "production" : nil].compactMap { $0 }
                missing = "The \(dirs.joined(separator: " and ")) note isn't in Anki yet (the card's directions changed during the send); press Send to Anki to add it."
            case .waiting: status = .waiting
            case .failed(let m): status = .failed; error = m
            }
        }
        // Notes for this card in Anki it doesn't track: kept on the card (shown on its chip and in the footer) until the next send/update.
        if status != .failed {
            error = [missing, untrackedNotesMessage(extra: attempt.extraNoteIDs, offRecognition: offRecognition.sorted(),
                                                    offProduction: offProduction.sorted(), uid: now.uid)]
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        // What went to Anki: the copy this send started from. A card that already had a note keeps its earlier
        // fingerprint (that note still holds the earlier text), so "edited since sent" isn't hidden by adding a direction.
        let added = attached
        let hadNotes = card.recognitionNoteID != nil || card.productionNoteID != nil
        let fingerprint: String? = added && (!hadNotes || now.sentFingerprint.isEmpty) ? card.contentFingerprint : nil
        return try store.updateSendState(id: now.id, status: status, recognitionNoteID: now.recognitionNoteID,
                                         productionNoteID: now.productionNoteID, lastError: error, sentAt: sentAt, sentFingerprint: fingerprint)
    }

    /// Outcome-only form (tests, simple callers).
    @discardableResult
    public static func record(_ outcome: Outcome, on card: PageCard, in store: PageStore) throws -> PageCard? {
        var a = Attempt(outcome: outcome)
        if case .sent(let ids) = outcome {
            var tmp = card; tmp.ankiNoteIDs = ids
            a.recognitionNoteID = tmp.recognitionNoteID; a.productionNoteID = tmp.productionNoteID
        }
        return try record(a, on: card, in: store)
    }

    /// Sends every waiting card (the owner pressed Send earlier while Anki was closed), skipping `skip`
    /// (cards another send is handling right now). Stops at the first unreachable answer and leaves the rest waiting.
    public func flushWaiting(in store: PageStore, skip: Set<Int64> = [], header: @Sendable (PageCard) -> CardMapping.Header = { _ in .init() }) async throws -> [PageCard] {
        var done: [PageCard] = []
        for card in try store.cards(status: .waiting) where !skip.contains(card.id) {
            let a = await attempt(card, header: header(card))
            if a.outcome == .waiting {
                // Keep any direction that did get in before Anki went away.
                if a.recognitionNoteID != nil || a.productionNoteID != nil { _ = try Self.record(a, on: card, in: store) }
                break
            }
            if let c = try Self.record(a, on: card, in: store) { done.append(c) }
        }
        return done
    }
}

/// Runs the sends of one card one at a time (two quick presses, the retry timer and a button), so the second one
/// finds the note the first added instead of adding another.
actor CardSendGate {
    static let shared = CardSendGate()
    private var busy: Set<String> = []
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    func acquire(_ key: String) async {
        guard busy.contains(key) else { busy.insert(key); return }
        // Ownership is handed over by `release`.
        await withCheckedContinuation { waiters[key, default: []].append($0) }
    }

    func release(_ key: String) {
        if var w = waiters[key], !w.isEmpty {
            let next = w.removeFirst()
            waiters[key] = w.isEmpty ? nil : w
            next.resume()
        } else {
            busy.remove(key)
        }
    }
}
