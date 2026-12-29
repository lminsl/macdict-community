import Foundation

/// A refined entry (kedict-refine `refined/<word>.json`, spec pilot-1 = round 1 and round2-v2 = round 2), read-only.
/// Shown beside the dictionary's own entry and the card editor as reference; never edited, never stored.
public struct RefinedEntry: Sendable, Equatable {
    /// A translation that was considered for an example and not used (`ko_alternatives`).
    public struct Alternative: Sendable, Equatable {
        public var ko: String
        public var source: String
        public var rejectedBecause: String
        public init(ko: String, source: String = "", rejectedBecause: String = "") {
            self.ko = ko; self.source = source; self.rejectedBecause = rejectedBecause
        }
        /// KE's own translation of this example (the spec always lists it when KE has one).
        public var isKE: Bool { source.uppercased().hasPrefix("KE") }
    }

    public struct Example: Sendable, Equatable {
        public var en: String
        public var ko: String
        /// `en_source` as written: "NOAD 1 ex2", "KE vt 1 ex3", "new (…)", "NOAD 2a ex1 (completed: …)". Empty in round 1.
        public var source: String
        /// `ko_source`: "KE (reused)", "KE (edited: …)", "new (…)".
        public var koSource: String
        /// What this example teaches.
        public var why: String
        public var alternatives: [Alternative]

        public init(en: String, ko: String, source: String, koSource: String = "", why: String = "", alternatives: [Alternative] = []) {
            self.en = en; self.ko = ko; self.source = source; self.koSource = koSource; self.why = why; self.alternatives = alternatives
        }

        /// The short provenance tag: "NOAD s1 ex2", "NOAD s2a ex1", "KE", "new"; empty when the file doesn't say (round 1).
        public var sourceTag: String { Self.tag(source) }

        static func tag(_ raw: String) -> String {
            let s = raw.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { return "" }
            let lower = s.lowercased()
            if lower.hasPrefix("noad") {
                // "NOAD 2a ex1 (completed: …)" → "NOAD s2a ex1"; POS-prefixed "NOAD n 1 ex1" / "NOAD noun 1b ex1" → "NOAD s1 ex1" /
                // "NOAD s1b ex1" (the section already names the POS); "NOAD PHRASES rise with the sun ex1" → "NOAD phrase ex1";
                // "NOAD noun ex2" → "NOAD ex2".
                var words: [String] = []
                for w in s.dropFirst(4).split(separator: " ") {
                    if w.hasPrefix("(") || w.hasPrefix("[") { break }   // the trailing note
                    words.append(String(w))
                }
                let isEx: (String) -> Bool = { w in
                    let l = w.lowercased()
                    return l.hasPrefix("ex") && l.count > 2 && l.dropFirst(2).allSatisfy(\.isNumber)
                }
                let exIndex = words.firstIndex(where: isEx)
                let head = exIndex.map { Array(words[..<$0]) } ?? words
                var parts = ["NOAD"]
                if head.contains(where: { ["phrases", "phrase"].contains($0.lowercased()) }) {
                    parts.append("phrase")
                } else if let sense = head.first(where: { $0.first?.isNumber == true }) {
                    parts.append("s" + sense)
                }
                if let exIndex { parts.append(words[exIndex].lowercased()) }
                return parts.joined(separator: " ")
            }
            if lower.hasPrefix("ke") { return "KE" }
            if lower.hasPrefix("new") { return "new" }
            if lower.hasPrefix("internal") { return "new" }
            return s.split(separator: " ").first.map(String.init) ?? s
        }

        /// The example was completed or edited from its source (shown as a small "edited" mark; the full note is the tooltip).
        public var enEdited: Bool { source.lowercased().contains("completed") || source.lowercased().contains("edited") }

        /// Where the chosen Korean came from, in a few words: "KE translation", "KE, edited", "new".
        public var koSourceLabel: String {
            let l = koSource.lowercased()
            if l.hasPrefix("ke") { return l.contains("edit") ? "KE translation, edited" : "KE translation" }
            if l.hasPrefix("new") { return "new translation" }
            return koSource
        }

        /// KE's own translation when it was not the one used (from the alternatives).
        public var keTranslation: Alternative? { alternatives.first { $0.isKE } }

        /// Something to show under "Translation choice" (round 2 always has this; round 1 has none).
        public var hasTranslationChoice: Bool { !koSource.isEmpty || !why.isEmpty || !alternatives.isEmpty }
    }

    public struct Sense: Sendable, Equatable {
        public var n: Int
        public internal(set) var parentN: Int?
        public internal(set) var displayNumber: String
        public var isSubsense: Bool { parentN != nil }
        public var pattern: String
        public var gloss: String
        public var note: String
        public var register: String
        public var examples: [Example]
        /// Round 2: true when the gloss maps 1-to-1 back to this English sense; nil in round 1.
        public var oneToOne: Bool?
        /// Round 2, when there is no 1-to-1 word: the closest single Korean word and which of its meanings is meant.
        public var closestWord: String
        public var meantMeaning: String
        /// `ke_map`: the Korean–English senses this one maps from, as the pipeline writes them ("vt 1", "lie2 vi 3 (…)").
        public var keMap: [String]
        /// `feedback_response` on the sense: how the pipeline says it addressed the owner's feedback (shown quietly in Compare).
        public var feedbackResponses: [String]

        public init(n: Int, pattern: String, gloss: String, note: String, register: String, examples: [Example],
                    oneToOne: Bool? = nil, closestWord: String = "", meantMeaning: String = "", keMap: [String] = [],
                    feedbackResponses: [String] = [], parentN: Int? = nil) {
            self.parentN = parentN
            self.displayNumber = String(n)
            self.n = n; self.pattern = pattern; self.gloss = gloss; self.note = note; self.register = register
            self.examples = examples; self.oneToOne = oneToOne; self.closestWord = closestWord; self.meantMeaning = meantMeaning
            self.keMap = keMap; self.feedbackResponses = feedbackResponses
        }

        /// A phrase gloss (no single 1-to-1 word) that names its closest word.
        public var isPhraseGloss: Bool { oneToOne == false && !closestWord.isEmpty }
    }

    /// A one-line extra sense (`more_senses`): a label ("2c", "phrasal verb bear down"), its pattern and gloss.
    public struct MoreSense: Sendable, Equatable {
        public var label: String
        public var pattern: String
        public var gloss: String
        /// The item's own register, when it has one ("informal"); the display maps it to a short label.
        public var register: String = ""
        public var text: String { [label, gloss].filter { !$0.isEmpty }.joined(separator: " ") }

        /// The label as a small tag: "NOAD n 1b [KE n 2 악행·비행]" → "1b", "NOAD n 1c (tennis) [KE n 6]" → "1c (tennis)",
        /// "NOAD phrase 'at fault'" → "phrase 'at fault'". The full label is the tooltip.
        public var shortLabel: String {
            var l = label
            while let open = l.firstIndex(of: "["), let close = l[open...].firstIndex(of: "]") { l.removeSubrange(open...close) }
            var words = l.split(separator: " ").map(String.init)
            if words.first?.uppercased() == "NOAD" { words.removeFirst() }
            if let f = words.first, ["n", "noun", "v", "verb", "vt", "vi", "adj", "adv"].contains(f.lowercased()), words.count > 1 { words.removeFirst() }
            return words.joined(separator: " ")
        }

        /// Where the English phrase of a more-sense item can be, in the shapes the pipeline has written, first found wins.
        public static let labelKeys = ["label", "phrase", "item", "expression", "en", "sense", "n"]
        /// Where its Korean can be.
        public static let glossKeys = ["gloss_ko", "gloss", "ko", "summary_ko", "text_ko", "text", "note_ko", "note"]

        /// A more-sense item in any shape: a string line, or an object with its phrase under label/phrase/item/expression/en/
        /// sense/n and its Korean under gloss_ko/gloss/ko/summary_ko/text_ko/text/note.
        public static func from(_ m: Any) -> MoreSense? {
            if let s = m as? String { return s.isEmpty ? nil : fromLine(s) }
            guard let d = m as? [String: Any] else { return nil }
            func value(_ k: String) -> String {
                if let i = d[k] as? Int { return String(i) }
                return RefinedEntry.string(d[k]).trimmingCharacters(in: .whitespaces)
            }
            // A register word in "label" ("informal") is not the phrase when a phrase key is there too.
            var label = labelKeys.dropFirst().lazy.map(value).first { !$0.isEmpty } ?? ""
            let own = value("label")
            if !own.isEmpty, label.isEmpty || label.range(of: #"^\d"#, options: .regularExpression) != nil { label = own }
            let gloss = glossKeys.lazy.map(value).first { !$0.isEmpty } ?? ""
            guard !gloss.isEmpty || !label.isEmpty else { return nil }
            return MoreSense(label: label, pattern: value("pattern"), gloss: gloss, register: value("register"))
        }

        /// Round 1 writes a more-sense as one string, "NOAD n 1b [KE n 2 …]: gloss": split off its label.
        static func fromLine(_ s: String) -> MoreSense {
            if s.uppercased().hasPrefix("NOAD "), let r = s.range(of: ": ") {
                return MoreSense(label: String(s[..<r.lowerBound]), pattern: "", gloss: String(s[r.upperBound...]))
            }
            return MoreSense(label: "", pattern: "", gloss: s)
        }
    }

    /// Reader text without the pipeline's provenance markers: a bare "(internal)", "(KE note, internal)", "(KE, internal)" or a
    /// rule code such as "(P6)". The original text stays available as the tooltip.
    public static func readerText(_ raw: String) -> String {
        var t = raw
        for marker in [" (internal)", " (KE note, internal)", " (KE, internal)", "(internal)", "(KE note, internal)", "(KE, internal)"] {
            t = t.replacingOccurrences(of: marker, with: "")
        }
        t = t.replacingOccurrences(of: #"\s?\(P\d+\)"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// A Korean–English sense the rewrite left out, with the reason (`dropped`).
    public struct Dropped: Sendable, Equatable {
        public var ke: String
        public var reason: String
        public init(ke: String, reason: String) { self.ke = ke; self.reason = reason }
    }

    /// One answer to the owner's feedback (`feedback_response`): `item` names a sense id ("1.noun.2"), a sense number or "entry".
    public struct FeedbackResponse: Sendable, Equatable {
        public var item: String
        public var text: String
        public init(item: String, text: String) { self.item = item; self.text = text }
    }

    public struct Section: Sendable, Equatable {
        public var homograph: Int
        public var pos: String
        public var senses: [Sense]
        public var more: [MoreSense]
        public var dropped: [Dropped] = []
        public var moreSenses: [String] { more.map(\.text) }
        public init(homograph: Int, pos: String, senses: [Sense], more: [MoreSense], dropped: [Dropped] = []) {
            self.homograph = homograph; self.pos = pos; self.senses = Self.numbered(senses); self.more = more; self.dropped = dropped
        }
    }

    /// Stable id of a refined sense in feedback files and the review store: "<homograph>.<pos>.<n>" ("1.verb.3").
    public static func senseID(homograph: Int, pos: String, n: Int) -> String {
        let slug = pos.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
        return "\(homograph).\(slug.isEmpty ? "sense" : slug).\(n)"
    }
    public func senseID(_ section: Section, _ sense: Sense) -> String { Self.senseID(homograph: section.homograph, pos: section.pos, n: sense.n) }

    /// Every sense with its id, in file order.
    public var allSenses: [(id: String, section: Section, sense: Sense)] {
        sections.flatMap { sec in sec.senses.map { (senseID(sec, $0), sec, $0) } }
    }

    /// Entry-level answers to the owner's feedback (`feedback_response` at the top of the file).
    public var feedbackResponses: [FeedbackResponse] = []

    /// The pipeline's answer(s) to the owner's feedback on one sense: its own `feedback_response`, plus top-level ones that name it.
    public func responses(forSense id: String, section: Section, sense: Sense) -> [String] {
        var out = sense.feedbackResponses
        let sameNumber = allSenses.filter { $0.sense.n == sense.n }.count
        for r in feedbackResponses {
            let k = r.item.trimmingCharacters(in: .whitespaces).lowercased()
            if k == id.lowercased() || k == "\(section.homograph).\(sense.n)" || (sameNumber == 1 && (k == "\(sense.n)" || k == "sense \(sense.n)" || k == "s\(sense.n)")) {
                out.append(r.text)
            }
        }
        return out
    }
    /// Answers addressed to the entry as a whole.
    public var entryResponses: [String] {
        feedbackResponses.filter { ["entry", "", "all", "general"].contains($0.item.trimmingCharacters(in: .whitespaces).lowercased()) }.map(\.text)
    }

    /// `feedback_response` in any of the shapes the pipeline may write: a string, a list of strings or objects, or {item: text}.
    static func responses(_ v: Any?) -> [FeedbackResponse] {
        func text(_ d: [String: Any]) -> String {
            for k in ["response", "text", "addressed", "how", "answer", "reply", "fix", "done"] { let t = string(d[k]); if !t.isEmpty { return t } }
            return ""
        }
        func item(_ d: [String: Any]) -> String {
            for k in ["item", "id", "sense", "sense_id", "ref", "n"] {
                if let i = d[k] as? Int { return String(i) }
                let t = string(d[k]); if !t.isEmpty { return t }
            }
            return "entry"
        }
        if let s = v as? String { return s.isEmpty ? [] : [FeedbackResponse(item: "entry", text: s)] }
        if let l = v as? [Any] {
            return l.flatMap { x -> [FeedbackResponse] in
                if let s = x as? String { return s.isEmpty ? [] : [FeedbackResponse(item: "entry", text: s)] }
                if let d = x as? [String: Any] { let t = text(d); return t.isEmpty ? [] : [FeedbackResponse(item: item(d), text: t)] }
                return []
            }
        }
        if let d = v as? [String: Any] {
            let t = text(d)
            if !t.isEmpty && (d["item"] != nil || d["id"] != nil || d["sense"] != nil) { return [FeedbackResponse(item: item(d), text: t)] }
            return d.keys.sorted().compactMap { k in
                if let s = d[k] as? String, !s.isEmpty { return FeedbackResponse(item: k, text: s) }
                if let dd = d[k] as? [String: Any] { let t = text(dd); return t.isEmpty ? nil : FeedbackResponse(item: k, text: t) }
                return nil
            }
        }
        return []
    }

    public enum Round: Sendable, Equatable { case one, two, other(String) }

    public var word: String
    public var specVersion: String
    public var sections: [Section]
    /// `top_note_ko` (round 2, optional).
    public var topNote: String = ""

    /// An entry MacDict wrote itself (A · auto-rewrite): `"round": "auto"` with a provenance block. Nil for older imported entries.
    public var auto: AutoProvenance?
    public var isAuto: Bool { auto != nil }

    public struct AutoProvenance: Sendable, Equatable {
        public var version: Int
        public var provider: String
        public var rulesVersion: String
        public var created: String

        /// "Codex", "Claude", "Anthropic API" (or the raw id).
        public var providerName: String { AIProviderID(rawValue: provider)?.displayName ?? provider }
    }

    /// pilot-1 = round 1 (spec v1), round2-* = round 2.
    public var round: Round {
        if isAuto { return .other("auto") }
        let v = specVersion.lowercased()
        if v.hasPrefix("round2") { return .two }
        if v.hasPrefix("pilot") || v.hasPrefix("round1") || v.isEmpty { return .one }
        return .other(specVersion)
    }

    public var roundLabel: String {
        if auto != nil { return "auto" }
        switch round {
        case .one: return "Round 1"
        case .two: return "Round 2"
        case .other(let v): return v
        }
    }

    /// The refined sense that matches a card's sense tag ("N2" → the noun section's sense 2).
    public func sense(posLabel: String?, number: Int?) -> Sense? {
        guard let number else { return nil }
        let key = posLabel.map { SenseRef.tag(posLabel: $0, sense: 0) } ?? ""
        let section = sections.first { !key.isEmpty && SenseRef.tag(posLabel: $0.pos, sense: 0) == key } ?? sections.first
        return section?.senses.first { $0.n == number }
    }

    static func string(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let l = v as? [String] { return l.joined(separator: ", ") }
        return ""
    }

    public static func parse(_ data: Data) -> RefinedEntry? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let word = obj["word"] as? String else { return nil }
        let entries = obj["entries"] as? [[String: Any]] ?? []
        let sections: [Section] = entries.map { e in
            let rows = e["senses"] as? [[String: Any]] ?? []
            let inferred = Section.legacyParents(rows)
            let senses: [Sense] = rows.compactMap { s in
                guard let n = s["n"] as? Int else { return nil }
                var examples: [Example] = []
                if let list = s["examples"] as? [[String: Any]] {
                    examples = list.map { x in
                        let alts: [Alternative] = (x["ko_alternatives"] as? [[String: Any]] ?? []).compactMap { a in
                            let ko = string(a["ko"])
                            return ko.isEmpty ? nil : Alternative(ko: ko, source: string(a["source"]), rejectedBecause: string(a["rejected_because"]))
                        }
                        return Example(en: string(x["en"]), ko: string(x["ko"]), source: string(x["en_source"]),
                                       koSource: string(x["ko_source"]), why: string(x["why"]), alternatives: alts)
                    }
                } else if let en = s["example_en"] as? String {
                    // pilot-1 files: one example per sense, no provenance recorded.
                    examples = [Example(en: en, ko: string(s["example_ko"]), source: "")]
                }
                let parent = s["parent_n"] as? NSNumber
                let explicit = parent.flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0 as? Int }
                return Sense(n: n, pattern: string(s["pattern"]), gloss: string(s["gloss_ko"]), note: string(s["note_ko"]),
                             register: string(s["register"]), examples: examples.filter { !$0.en.isEmpty },
                             oneToOne: s["one_to_one"] as? Bool, closestWord: string(s["closest_word"]), meantMeaning: string(s["meant_meaning"]),
                             keMap: (s["ke_map"] as? [Any] ?? []).compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
                             feedbackResponses: responses(s["feedback_response"]).map(\.text), parentN: explicit ?? inferred[n])
            }
            let more: [MoreSense] = (e["more_senses"] as? [Any] ?? []).compactMap(MoreSense.from)
            let dropped: [Dropped] = (e["dropped"] as? [Any] ?? []).compactMap { d in
                if let s = d as? String { return s.isEmpty ? nil : Dropped(ke: s, reason: "") }
                guard let d = d as? [String: Any] else { return nil }
                let ke = string(d["ke"]).isEmpty ? string(d["sense"]) : string(d["ke"])
                return ke.isEmpty ? nil : Dropped(ke: ke, reason: string(d["reason"]))
            }
            return Section(homograph: e["homograph"] as? Int ?? 1, pos: string(e["pos"]), senses: senses, more: more, dropped: dropped)
        }
        var entry = RefinedEntry(word: word, specVersion: string(obj["spec_version"]), sections: sections, topNote: string(obj["top_note_ko"]))
        entry.feedbackResponses = responses(obj["feedback_response"])
        if obj["round"] as? String == "auto" {
            let p = obj["provenance"] as? [String: Any] ?? [:]
            entry.auto = AutoProvenance(version: obj["version"] as? Int ?? 1, provider: string(p["provider"]), rulesVersion: string(p["rules_version"]),
                                        created: string(p["created"]))
        }
        return entry
    }
}

/// Finds `refined/<word>.json` in a folder the owner chooses (Settings, or MACDICT_COMMUNITY_REFINED_DIR).
public struct RefinedLibrary: Sendable {
    public var folder: URL?

    public init(folder: URL?) { self.folder = folder }

    /// The default local folder for refined entries.
    public static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacDict Community/refined", isDirectory: true)
    }

    /// Why a word has no refined entry, for the quiet state in the Refined tab.
    public enum Absence: Sendable, Equatable {
        /// No folder set in Settings (and no synced default folder).
        case noFolder
        /// The folder named in Settings isn't there (not synced yet, or a typo).
        case folderMissing(String)
        /// The folder is there; this word just isn't refined yet.
        case notRefinedYet(folderWordCount: Int)
    }

    public var absence: Absence {
        guard let folder else { return .noFolder }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            return .folderMissing((folder.path as NSString).abbreviatingWithTildeInPath)
        }
        return .notRefinedYet(folderWordCount: words.count)
    }

    public func entry(for word: String) -> RefinedEntry? {
        // A file name must be a plain word: no paths out of the folder (fileURL checks); other spellings of the word find its file.
        guard let url = fileURL(for: word) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return RefinedEntry.parse(data)
    }

    public var words: [String] {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
    }
}
