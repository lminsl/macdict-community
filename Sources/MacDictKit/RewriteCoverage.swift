import Foundation

// The coverage check on a rewrite (after the strict validator): every numbered Korean–English sense ends up somewhere, and the
// slips an audit of the refined folder found are flagged. Its problems go to the same single targeted retry as the validator's.
// It reads only the entry JSON and the KE text the app already built (RewriteSources); nothing is stored.

public enum RewriteCoverage {

    /// One KE sense: its part of speech ("vt", "vi", "v", "n", "adj", …) and its number (0 = an entry with one unnumbered sense).
    public struct KESense: Hashable, Sendable, CustomStringConvertible {
        public var pos: String
        public var n: Int
        public var description: String { n == 0 ? pos : "\(pos) \(n)" }
    }

    // MARK: KE senses from the source text

    static let posHeads: [(String, String)] = [
        ("대명사", "pron"), ("타동사", "vt"), ("자동사", "vi"), ("조동사", "aux"), ("형용사", "adj"), ("감탄사", "int"), ("접속사", "conj"),
        ("전치사", "prep"), ("접두사", "prefix"), ("접미사", "suffix"), ("명사", "n"), ("동사", "v"), ("부사", "adv"), ("숙어", "idiom"), ("약어", "abbr"),
    ]
    static let posHeadMap = Dictionary(uniqueKeysWithValues: posHeads)
    static let posAlternation = posHeads.map(\.0).joined(separator: "|")
    static let brackets = #"【[^】]*】|\[[^\]]*\]|〈[^〉]*〉|《[^》]*》|\([^()]*\)|（[^（）]*）|〔[^〕]*〕"#

    static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    static let tokenRE = regex("(\(posAlternation))|(?<![\\d.])(\\d{1,2})\\.(?!\\d)")
    static let exampleRE = regex("▸[^▸]*?(?=(?<![\\d.])\\d{1,2}\\.(?!\\d)|타동사|자동사|명사|형용사|부사|동사|전치사|접속사|숙어|$)")

    /// The numbered senses of the KE entries (top-level numbers under each part-of-speech head; idiom sections and
    /// ① ② subsenses are not counted). Capitalized homographs of a lowercase word (names, acronyms) and pure
    /// cross-references ("＝jo1") are skipped; an entry with no numbers counts as one sense.
    public static func keSenses(_ ke: [String], word: String) -> [KESense] {
        var out: [KESense] = []
        let lowerWord = word.first.map { $0.isLowercase } ?? true
        for text in ke {
            let parts = text.components(separatedBy: "|")
            let head = parts.first?.trimmingCharacters(in: .whitespaces) ?? ""
            if lowerWord, head.first?.isUppercase == true { continue }
            var body = parts.count >= 3 ? parts.dropFirst(2).joined(separator: "|") : text
            if body.range(of: #"^\s*\S{0,6}\s*[＝=]"#, options: .regularExpression) != nil { continue }
            for _ in 0..<3 { body = body.replacingOccurrences(of: brackets, with: " ", options: .regularExpression) }
            let ns0 = body as NSString
            body = exampleRE.stringByReplacingMatches(in: body, range: NSRange(location: 0, length: ns0.length), withTemplate: " ")
            let ns = body as NSString
            var pos: String?
            var posEnd = -999
            var block: String?
            var last = 0
            var found: [KESense] = []
            var firstPos: String?
            for m in tokenRE.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
                if m.range(at: 1).location != NSNotFound {
                    pos = posHeadMap[ns.substring(with: m.range(at: 1))]
                    if firstPos == nil { firstPos = pos }
                    posEnd = m.range.location + m.range.length
                    if pos == "idiom" { block = nil }
                    continue
                }
                guard let k = Int(ns.substring(with: m.range(at: 2))) else { continue }
                if k == 1, let p = pos, m.range.location - posEnd <= 12 {
                    block = p; last = 1
                    if p != "idiom" { found.append(KESense(pos: p, n: 1)) }
                } else if let b = block, b != "idiom", k > last, k <= last + 2 {
                    last = k; found.append(KESense(pos: b, n: k))
                }
            }
            if found.isEmpty, let p = firstPos, p != "idiom" { found.append(KESense(pos: p, n: 0)) }
            for f in found where !out.contains(f) { out.append(f) }
        }
        return out
    }

    // MARK: KE references in the entry

    static let refPos: [String: String] = [
        "vt": "vt", "v.t.": "vt", "transitive": "vt", "타동사": "vt", "vi": "vi", "v.i.": "vi", "intransitive": "vi", "자동사": "vi",
        "v": "v", "verb": "v", "동사": "v", "n": "n", "noun": "n", "명사": "n", "a": "adj", "adj": "adj", "adjective": "adj", "형용사": "adj",
        "ad": "adv", "adv": "adv", "adverb": "adv", "부사": "adv", "prep": "prep", "preposition": "prep", "전치사": "prep",
        "conj": "conj", "conjunction": "conj", "접속사": "conj", "pron": "pron", "pronoun": "pron", "대명사": "pron",
        "int": "int", "interj": "int", "interjection": "int", "감탄사": "int", "aux": "aux", "조동사": "aux",
    ]
    static let refPairRE: NSRegularExpression = {
        let alt = refPos.keys.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return regex("(?<![A-Za-z가-힣])(\(alt))(?![A-Za-z가-힣])\\.?\\s*(\\d{1,2}(?:\\s*(?:[-–~]|,|and|/)\\s*\\d{1,2}(?![a-z]))*)?")
    }()
    static let refCut = #"(?<![A-Za-z])(?:NOAD|MW)(?![A-Za-z])|:|—|\(|（|\bex\s*\d|\bexample|=|→|;"#

    struct Ref: Hashable { var pos: String?; var n: Int? }

    /// The references in one KE-context string ("KE vt 2, 4", "n 1-3", "KE 3 ex1"): pos + numbers; a bare leading number.
    static func refs(in raw: String) -> Set<Ref> {
        var s = raw.replacingOccurrences(of: #"^\s*KE\S*"#, with: "", options: .regularExpression)
        if let r = s.range(of: refCut, options: .regularExpression) { s = String(s[..<r.lowerBound]) }
        // "KE joe 1 2" / "KE primer1 n1": a leading headword (with its homograph number) is not a reference.
        if let m = s.range(of: #"^\s*[A-Za-z][A-Za-z·'-]{1,}\d?"#, options: .regularExpression),
           refPos[s[m].trimmingCharacters(in: .whitespaces).lowercased()] == nil,
           !s[m].trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("entry") {
            s = String(s[m.upperBound...])
            if let two = s.range(of: #"^\s*\d{1,2}\s+(?=\d)"#, options: .regularExpression) { s = String(s[two.upperBound...]) }
        }
        var out = Set<Ref>()
        let ns = s as NSString
        for m in refPairRE.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let pos = refPos[ns.substring(with: m.range(at: 1))]
            guard m.range(at: 2).location != NSNotFound else { out.insert(Ref(pos: pos, n: nil)); continue }
            for piece in ns.substring(with: m.range(at: 2)).components(separatedBy: CharacterSet(charactersIn: ",/")).flatMap({ $0.components(separatedBy: "and") }) {
                let r = piece.components(separatedBy: CharacterSet(charactersIn: "-–~")).map { $0.trimmingCharacters(in: .whitespaces) }
                if r.count == 2, let a = Int(r[0]), let b = Int(r[1]), a <= b, b - a < 30 { for k in a...b { out.insert(Ref(pos: pos, n: k)) } }
                else if let k = Int(r[0]) { out.insert(Ref(pos: pos, n: k)) }
            }
        }
        if out.isEmpty, let m = s.range(of: #"^\s*[¹²³]?\s*\d{1,2}(\s*[-–~]\s*\d{1,2})?(?![\d.])"#, options: .regularExpression) {
            let nums = s[m].components(separatedBy: CharacterSet(charactersIn: "-–~")).compactMap { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: " ¹²³"))) }
            if let a = nums.first { for k in a...(nums.last.map { max($0, a) } ?? a) { out.insert(Ref(pos: nil, n: k)) } }
        }
        if out.isEmpty { out.insert(Ref(pos: nil, n: nil)) }
        return out
    }

    static func textOf(_ v: Any) -> String {
        if let s = v as? String { return s }
        return (try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .withoutEscapingSlashes])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// The pieces of a string that follow a "KE" tag (a cite, a dropped line, a more_senses item).
    static func keSegments(_ s: String) -> [String] {
        let ns = s as NSString
        return regex("(?<![A-Za-z])KE(?![A-Za-z])").matches(in: s, range: NSRange(location: 0, length: ns.length)).map {
            let start = $0.range.location + $0.range.length
            return ns.substring(with: NSRange(location: start, length: min(40, ns.length - start)))
        }
    }

    static func collectRefs(_ obj: [String: Any]) -> Set<Ref> {
        var out = Set<Ref>()
        for e in obj["entries"] as? [[String: Any]] ?? [] {
            for s in e["senses"] as? [[String: Any]] ?? [] {
                for k in s["ke_map"] as? [Any] ?? [] { if let t = k as? String, !t.trimmingCharacters(in: .whitespaces).isEmpty { out.formUnion(refs(in: t)) } }
                for c in s["cite"] as? [Any] ?? [] { for seg in keSegments(textOf(c)) { out.formUnion(refs(in: seg)) } }
            }
            for key in ["dropped", "more_senses"] {
                for item in e[key] as? [Any] ?? [] {
                    if let d = item as? [String: Any] {
                        for f in ["ke", "ke_map", "ke_ref", "source"] {
                            let vals: [Any] = (d[f] as? [Any]) ?? (d[f].map { [$0] } ?? [])
                            for v in vals { out.formUnion(refs(in: textOf(v))) }
                        }
                    }
                    for seg in keSegments(textOf(item)) { out.formUnion(refs(in: seg)) }
                }
            }
        }
        return out
    }

    static func covers(_ r: Ref, _ s: KESense) -> Bool {
        let posOK = r.pos == nil || r.pos == s.pos || (r.pos == "v" && ["vt", "vi"].contains(s.pos)) || (s.pos == "v" && ["vt", "vi"].contains(r.pos ?? ""))
        guard posOK else { return false }
        if s.n == 0 { return r.n == nil || r.n == 1 || r.n == 0 }
        return r.n == s.n
    }

    /// KE senses the entry does not account for (no ke_map, more_senses or dropped reference).
    public static func unaccounted(_ obj: [String: Any], word: String, sources: RewriteSources) -> (missing: [KESense], total: Int) {
        let senses = keSenses(sources.ke, word: word)
        let refs = collectRefs(obj)
        return (senses.filter { s in !refs.contains { covers($0, s) } }, senses.count)
    }

    // MARK: The other flags

    static let metaPatterns = [LearningText.sourceWord, LearningText.pipelineWord, LearningText.scopeTalk]
    static let grammarCode = #"\[[^\]]*\]|(?<![A-Za-z])(V|N|O|S|NP|VP|ADJ|ADV|Adj|Adv|obj|sth|sb)(?![A-Za-z])|(?i:(?<![A-Za-z])(no object|with object|with adverbial|countable|uncountable|mass noun|count noun|transitive|intransitive|attributive|predicative)(?![A-Za-z]))|가산|불가산|목적어|타동사|자동사"#
    static let noteGrammar = #"\[(no object|with object)[^\]]*\]|(?i:(?<![A-Za-z])(countable|uncountable|transitive|intransitive|attributive|predicative)(?![A-Za-z]))|가산|불가산|타동사|자동사|목적어"#

    static func has(_ s: String, _ p: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
    static func str(_ v: Any?) -> String { (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    static func key(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: #"[^a-z0-9']+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Meta text (a source dictionary, a sense number, pipeline words) in a learner field.
    static func isMeta(_ s: String, korean: Bool) -> Bool {
        guard !s.isEmpty else { return false }
        if metaPatterns.contains(where: { has(s, $0) }) { return true }
        return korean && has(s, LearningText.senseNumber)
    }

    /// The pieces of a descriptive gloss that would give it away when pasted into an example's Korean: each part (split at
    /// , ; / and "-거나") of three or more words, without its last word (whose ending changes: 끝내다 → 끝냈다).
    static func glossPhrases(_ g: String) -> [String] {
        g.replacingOccurrences(of: #"\([^)]*\)|（[^）]*）"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"거나\s"#, with: ",", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: ",;/，；"))
            .compactMap { part -> String? in
                let words = part.split(separator: " ").map(String.init)
                guard words.count >= 3 else { return nil }
                let head = words.dropLast().joined(separator: " ")
                return head.filter({ ("가"..."힣").contains($0) }).count >= 4 ? head : nil
            }
    }

    /// Examples (in senses with one_to_one false) whose Korean contains a piece of the descriptive gloss.
    public static func transplants(_ obj: [String: Any]) -> Int {
        var n = 0
        for e in obj["entries"] as? [[String: Any]] ?? [] {
            for s in e["senses"] as? [[String: Any]] ?? [] where (s["one_to_one"] as? Bool) != true {
                let phrases = glossPhrases(str(s["gloss_ko"]))
                guard !phrases.isEmpty else { continue }
                for x in s["examples"] as? [[String: Any]] ?? [] where phrases.contains(where: { str(x["ko"]).contains($0) }) { n += 1 }
            }
        }
        return n
    }

    public static func isFragment(_ en: String) -> Bool {
        let t = en.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = t.first else { return true }
        if first.isLowercase { return true }
        if !has(t, #"[.!?]["'’”)]?$"#) { return true }
        if t.split(separator: " ").count < 4 { return true }
        return has(t, #"\.\.\.|…|\bone's\b|\bsomeone\b|\bsomething\b|\bsb\b|\bsth\b"#)
    }

    /// Problems in fields the Refined screen already cleans up since 7707c44 (pattern codes, register notes, source tags in
    /// More senses, source or grammar talk in notes). They still go to the retry for new files; `content: true` leaves them out.
    public static func isCosmetic(_ problem: String) -> Bool {
        has(problem, #"\.pattern "|\.register has|more_senses\[\d+\] has|note_ko (mentions|is a grammar)|^top_note_ko"#)
    }

    /// Every problem, in words the targeted retry can act on. Empty = the entry passes. `content`: only the content problems.
    public static func problems(_ obj: [String: Any], word: String, sources: RewriteSources, content: Bool = false) -> [String] {
        let all = allProblems(obj, word: word, sources: sources)
        return content ? all.filter { !isCosmetic($0) } : all
    }

    static func allProblems(_ obj: [String: Any], word: String, sources: RewriteSources) -> [String] {
        var out: [String] = []
        let (missing, _) = unaccounted(obj, word: word, sources: sources)
        if !missing.isEmpty {
            out.append("KE senses not accounted for: " + missing.map { "KE \($0)" }.joined(separator: ", ")
                       + ". Put each in a sense's ke_map, in a more_senses item's ke_map ({\"label\", \"gloss_ko\", \"ke_map\": [\"KE n 5\"]}) if it is a real current use, or in dropped as {\"ke\": \"KE n 5\", \"reason\"}")
        }
        if isMeta(str(obj["top_note_ko"]), korean: true) { out.append("top_note_ko has source or pipeline text: rewrite it about the word only") }
        var exampleAt: [String: String] = [:]
        for (ei, e) in (obj["entries"] as? [[String: Any]] ?? []).enumerated() {
            let ep = "entries[\(ei)]"
            for (si, s) in (e["senses"] as? [[String: Any]] ?? []).enumerated() {
                let p = "\(ep).senses[\(si)]"
                let gloss = str(s["gloss_ko"])
                let one = s["one_to_one"] as? Bool
                let checks = (s["gloss_check"] as? [[String: Any]]) ?? []
                func verdict(_ c: [String: Any]) -> String { str(c["verdict"]).lowercased() }
                if one == false, !checks.isEmpty {
                    let own = checks.first { str($0["ko"]) == gloss }
                    // Only a single word: a checked phrase gloss with one_to_one false is the frame rule working as meant.
                    if let own, verdict(own).hasPrefix("1-to-1"), !gloss.contains(" "), gloss.count <= 8 {
                        out.append("\(p): one_to_one is false but gloss_check marks the gloss \"\(gloss)\" itself 1-to-1: set one_to_one true (and drop closest_word/meant_meaning) or correct the verdict")
                    }
                }
                if one == true {
                    let parts = gloss.replacingOccurrences(of: #"\([^)]*\)|（[^）]*）"#, with: "", options: .regularExpression)
                        .components(separatedBy: CharacterSet(charactersIn: ",;·/，；")).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    if parts.count >= 3 { out.append("\(p): one_to_one is true but gloss_ko lists \(parts.count) equivalents (\"\(gloss)\"): keep the one 1-to-1 word, or set one_to_one false") }
                }
                // learner fields
                let pattern = str(s["pattern"])
                if has(pattern, grammarCode) || isMeta(pattern, korean: false) { out.append("\(p).pattern \"\(pattern)\" has grammar codes or labels: write a usage frame with the headword (\"\(word) to + 일\") or just the headword") }
                for f in ["gloss_ko", "closest_word", "meant_meaning", "register"] where isMeta(str(s[f]), korean: true) {
                    out.append("\(p).\(f) has source or pipeline text: \"\(str(s[f]).prefix(60))\"")
                }
                let note = str(s["note_ko"])
                if isMeta(note, korean: true) { out.append("\(p).note_ko mentions a source dictionary, a sense number or the pipeline: rewrite it about the word only") }
                else if has(note, noteGrammar) { out.append("\(p).note_ko is a grammar remark (\(note.prefix(40))…): say something about meaning or usage, or leave it empty") }
                let examples = (s["examples"] as? [[String: Any]]) ?? []
                var transplanted = 0
                let phrases = one == true ? [] : glossPhrases(gloss)
                for (xi, x) in examples.enumerated() {
                    let xp = "\(p).examples[\(xi)]"
                    let en = str(x["en"]), ko = str(x["ko"])
                    if !phrases.isEmpty, phrases.contains(where: { ko.contains($0) }) { transplanted += 1 }
                    if isMeta(en, korean: false) || isMeta(ko, korean: true) { out.append("\(xp) has source or pipeline text in en/ko") }
                    if has(str(x["en_source"]), #"(?i)complet"#), isFragment(en) {
                        out.append("\(xp): en_source says completed but \"\(en.prefix(60))\" is still a fragment: write a complete sentence")
                    }
                    let k = key(en)
                    if !k.isEmpty {
                        if let other = exampleAt[k], !other.hasPrefix(p + ".") {
                            out.append("\(xp) repeats an example already used in \(other.components(separatedBy: ".examples").first ?? other): give each sense its own example")
                        } else if exampleAt[k] == nil { exampleAt[k] = xp }
                    }
                }
                if examples.count >= 2, transplanted == examples.count {
                    out.append("\(p): the gloss phrase \"\(gloss)\" is pasted into every example's Korean: translate each sentence the way a Korean writer would (use the ordinary word: 해고했다, 기소되었다)")
                }
            }
            for (mi, m) in (e["more_senses"] as? [Any] ?? []).enumerated() {
                let d = m as? [String: Any]
                let label = d.map { str($0["label"]) } ?? str(m)
                let g = d.map { str($0["gloss_ko"]) } ?? ""
                if isMeta(label, korean: false) || isMeta(g, korean: true) { out.append("\(ep).more_senses[\(mi)] has source tags or pipeline text: write {\"label\": English phrase, \"gloss_ko\": Korean} only") }
            }
            for (di, d) in (e["dropped"] as? [Any] ?? []).enumerated() {
                if let d = d as? [String: Any], str(d["reason"]).isEmpty, str(d["why"]).isEmpty { out.append("\(ep).dropped[\(di)] has no reason") }
            }
        }
        return out
    }
}

extension RewriteSources {
    /// The Korean–English and NOAD text for a word, read the way the app builds it for a rewrite (PageModel.rewriteSources):
    /// exact headwords, up to 6 entries per dictionary, duplicates dropped.
    public static func fromSystemDictionaries(_ word: String) -> RewriteSources {
        let engine = LookupEngine(backend: SystemDictionaryBackend(), speller: SystemSpellingGuesser())
        let outcome = engine.lookup(LookupRequest(query: word, exactOnly: true, dictionaries: [.koreanEnglish, .english]))
        func texts(_ d: DictionaryID) -> [String] {
            var seen = Set<String>(), out: [String] = []
            for item in outcome.groups.first(where: { $0.dictionary == d })?.items ?? [] {
                let t = outcome.record(for: item).plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty, seen.insert(t).inserted { out.append(t) }
                if out.count >= 6 { break }
            }
            return out
        }
        return RewriteSources(ke: texts(.koreanEnglish), noad: texts(.english))
    }
}
