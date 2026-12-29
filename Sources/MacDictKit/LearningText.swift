import Foundation

/// Compare as a screen for learning a word: small, mechanical text helpers over a refined entry's own fields
/// (display only; the refined files are never changed).
public enum LearningText {

    // MARK: Meta trim

    // SwiftUI asks for the same glosses and notes on each selection and layout pass.
    // NSCache synchronizes access and may discard results under memory pressure.
    private final class TrimCache: @unchecked Sendable {
        let values = NSCache<NSData, NSString>()
        init() { values.countLimit = 2048 }
    }
    private static let trimmed = TrimCache()

    /// Removes the notes about how the rewrite was made, which files carry inside the learner's text:
    /// parentheticals that name a source dictionary, a sense number or the pipeline ("(sense 3)", "(NOAD 라벨 [no object])",
    /// "(KE vt 1)", "(internal)", "(T17)", "(see noad_flaws)"), and whole sentences or ";" clauses that are about a source
    /// dictionary, the pipeline's rules or its scope ("NOAD는 이 뜻을 [no object]로 표시.", "…적용 대상 10개 단어에…",
    /// "Exempt: …", "MW check pending"). Anything else stays as written.
    public static func trimMeta(_ s: String) -> String {
        guard !s.isEmpty else { return "" }
        guard s.utf8.count <= 4096 else { return trimUncached(s) }
        let key = Data(s.utf8) as NSData
        if let found = trimmed.values.object(forKey: key) { return found as String }
        let result = trimUncached(s)
        trimmed.values.setObject(result as NSString, forKey: key)
        return result
    }

    private static func trimUncached(_ s: String) -> String {
        var t = s
        // Rule-code prefixes glued to text: "T14/T24: …", "R2-rule3: …".
        t = t.replacingOccurrences(of: #"(?<![A-Za-z0-9])(T\d+|R\d+-rule\d*)(\s*[/,]\s*(T\d+|R\d+-rule\d*))*\s*:\s*"#, with: "", options: .regularExpression)
        // Parentheticals (one level, either paren style) that are about sources, sense numbers or the pipeline.
        if let re = try? NSRegularExpression(pattern: parenPattern) {
            let ns = t as NSString
            var out = ""
            var last = 0
            for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                let piece = ns.substring(with: m.range)
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                if !isMeta(piece) { out += piece }
                last = m.range.location + m.range.length
            }
            out += ns.substring(from: last)
            t = out
        }
        // "sense 3" left in running text ("동사 sense 1의 명사형으로").
        t = t.replacingOccurrences(of: #"(?i)(동사|명사|형용사|부사)?\s*\bsenses?\s*\d+[a-z]?(의|에서|과|와|은|는)?\s*"#, with: " ", options: .regularExpression)
        // Sentences and ";" clauses about a source dictionary or the pipeline.
        let clauses = splitClauses(t)
        if clauses.contains(where: { isMetaSentence($0.text) }) {
            t = clauses.filter { !isMetaSentence($0.text) }.map { $0.text + $0.end }.joined(separator: " ")
        }
        return tidy(t)
    }

    /// A parenthetical, with one level of parentheses inside it allowed ("(KE vt 2 '(off)')").
    static let parenPattern = #"\s*[(（](?:[^()（）]|[(（][^()（）]*[)）])*[)）]"#

    static func tidy(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+([;:,.])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"^[\s;:,.·—]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[;:,]\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let sourceWord = #"(?<![A-Za-z])(NOAD|KE|MW|Merriam|Oxford)(?![A-Za-z])"#
    static let senseNumber = #"(?i)(?<![A-Za-z])(sense|senses|subsense|bullet)(?![a-z])\s*\d?|(?<![A-Za-z])(vt|vi|n|adj|adv)\s+\d+(?![\d])|^\s*[(（]\s*\d+[a-z]?(\s*[-–,]\s*\d*[a-z]?)*\s*[)）]$"#
    /// The pipeline's own words: tags, rule ids, field names, file paths, verification status, exemptions.
    static let pipelineWord = #"(?i)(?<![A-Za-z])internal(?![A-Za-z])|(?<![A-Za-z0-9])(R\d+-rule\d*|T\d{1,2}|P\d{1,2}|G\d)(?![A-Za-z0-9])|more_senses|closest_word|meant_meaning|noad_flaws|gloss_check|one_to_one|ke_map|top_note|note_ko|gloss_ko|en_source|ko_source|unverified|(?<![A-Za-z])src/|\.md(?![A-Za-z])|\.txt(?![A-Za-z])|(?<![A-Za-z])exempt|no example|1-to-1|1:1 (단어|대응)|일대일 (단어|대응)"#
    /// Talk about the run itself: its scope, the owner's request, the spec, the pilot.
    static let scopeTalk = #"(?i)적용 대상|이번 (사용자 |수정 )?요청|이 요청에서|요청에 따라|명세|정제 기준|(?<![A-Za-z])spec(?![A-Za-z])|pilot|round ?\d|this request|out of scope|omitted from|main list|not in the main"#

    static func isMeta(_ piece: String) -> Bool {
        piece.range(of: sourceWord, options: .regularExpression) != nil || piece.range(of: senseNumber, options: .regularExpression) != nil
            || piece.range(of: pipelineWord, options: .regularExpression) != nil || piece.range(of: scopeTalk, options: .regularExpression) != nil
    }

    static func isMetaSentence(_ s: String) -> Bool {
        s.range(of: sourceWord, options: .regularExpression) != nil || s.range(of: pipelineWord, options: .regularExpression) != nil
            || s.range(of: scopeTalk, options: .regularExpression) != nil
    }

    /// Sentences ending in ". " (or the end); a period inside a word or a number is not an end.
    static func splitSentences(_ s: String) -> [String] { splitClauses(s, semicolons: false).map { $0.text + $0.end } }

    /// Sentences and ";" clauses outside brackets, each with the mark that ended it ("." / ";" / "").
    static func splitClauses(_ s: String, semicolons: Bool = true) -> [(text: String, end: String)] {
        var out: [(String, String)] = []
        var cur = ""
        var depth = 0
        let chars = Array(s)
        for (i, ch) in chars.enumerated() {
            switch ch {
            case "(", "（", "[", "〔", "〈", "《": depth += 1
            case ")", "）", "]", "〕", "〉", "》": depth = max(0, depth - 1)
            default: break
            }
            let atEnd = i + 1 == chars.count || chars[i + 1] == " "
            if depth == 0, (ch == "." && atEnd) || (semicolons && (ch == ";" || ch == "；" || ((ch == "!" || ch == "?") && i + 1 < chars.count && chars[i + 1] == " "))) {
                let text = cur.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { out.append((text, ch == ";" || ch == "；" ? ";" : String(ch))) }
                cur = ""
                continue
            }
            cur.append(ch)
        }
        let rest = cur.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { out.append((rest, "")) }
        return out
    }

    // MARK: Long notes

    /// The first clause of a note and the rest: cut at the first ";" or sentence end outside brackets.
    public static func firstClause(_ note: String) -> (head: String, rest: String) {
        var depth = 0
        let chars = Array(note)
        for (i, ch) in chars.enumerated() {
            switch ch {
            case "(", "（", "[", "〔", "〈", "《": depth += 1
            case ")", "）", "]", "〕", "〉", "》": depth = max(0, depth - 1)
            case ";", "；":
                if depth == 0 { return split(chars, at: i, keep: false) }
            case ".", "。":
                if depth == 0, i + 1 < chars.count, chars[i + 1] == " " { return split(chars, at: i, keep: true) }
            default: break
            }
        }
        return (note, "")
    }

    private static func split(_ chars: [Character], at i: Int, keep: Bool) -> (head: String, rest: String) {
        let head = String(chars[..<(keep ? i + 1 : i)]).trimmingCharacters(in: .whitespaces)
        let rest = String(chars[(i + 1)...]).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? (String(chars), "") : (head, rest)
    }

    // MARK: Watch out

    /// The ✗-marked mistakes in a note ("✗attend to/at the wedding", "×attend to school"), in order, without duplicates.
    public static func watchOut(_ text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"[✗✘×✕]\s*([^()（）\[\];；,，。✗✘×✕]+)"#) else { return [] }
        let ns = text as NSString
        var out: [String] = []
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
            var item = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            // A sentence end glued on ("✗attend to school. 회사에…") ends the item.
            if let dot = item.range(of: ". ") { item = String(item[..<dot.lowerBound]) }
            item = item.trimmingCharacters(in: CharacterSet(charactersIn: " .'\"‘’“”"))
            if !item.isEmpty, item.count <= 60, !out.contains(item) { out.append(item) }
        }
        return out
    }

    // MARK: Examples

    /// The dictionary an example sentence was taken from (NOAD or Korean–English), or nil when the rewrite wrote it.
    /// Only these can go on a card: the owner's cards never carry AI text.
    public static func dictionarySource(of example: RefinedEntry.Example) -> DictionaryID? {
        let tag = example.sourceTag.uppercased()
        if tag.hasPrefix("NOAD") { return .english }
        if tag.hasPrefix("KE") { return .koreanEnglish }
        return nil
    }
}

// MARK: - What a learner sees (display only; the refined files are never changed)

extension LearningText {

    static func hasHangul(_ s: String) -> Bool { s.range(of: "[가-힣]", options: .regularExpression) != nil }

    // MARK: Note

    /// The note as shown: meta trimmed, the ✗ forms left to the Watch out line, and grammar lectures dropped
    /// (a note that is only grammar shows nothing; the ✗ forms still show).
    public static func note(_ raw: String) -> String {
        var t = trimMeta(RefinedEntry.readerText(raw))
        // Parentheticals that only hold ✗ forms: the Watch out line shows them.
        t = t.replacingOccurrences(of: #"\s*[(（][^()（）]*[✗✘×✕][^()（）]*[)）]"#, with: "", options: .regularExpression)
        // Dictionary grammar labels.
        t = t.replacingOccurrences(of: #"\[(no object|with object|with adverbial|mass noun|count noun|in singular|in plural|treated as)[^\]]*\]"#,
                                   with: "", options: [.regularExpression, .caseInsensitive])
        let clauses = splitClauses(t)
        let kept = clauses.filter { !isGrammarClause($0.text) }
        t = kept.map { $0.text + $0.end }.joined(separator: " ")
        return tidy(t)
    }

    static let grammarTalk = #"(?i)목적어|전치사|타동사|자동사|수동|불가산|가산|셀 수 (있|없)|복수형|복수로|단수|명사 앞|명사로|서술적|한정적|부정사|과거분사|현재분사|3인칭|조동사|연결동사|주어|구문|조사|을/를|'~에'|원형|부사어|형용사와|(?<![A-Za-z])(countable|uncountable|transitive|intransitive|attributive|predicative|passive|plural|singular|infinitive|participle|no object|with object)(?![A-Za-z])"#

    static func isGrammarClause(_ s: String) -> Bool { s.range(of: grammarTalk, options: .regularExpression) != nil }

    // MARK: Pattern

    /// A pattern only when it is a short usage frame with the headword a learner would copy ("attend to", "attend + 장소",
    /// "be set in/at + place/time"); bare grammar codes ([N], V + obj, marquise + N), labels and explanations give "".
    public static func pattern(_ raw: String, headword: String) -> String {
        let hw = headword.lowercased().trimmingCharacters(in: .whitespaces)
        guard !hw.isEmpty else { return "" }
        var t = trimMeta(raw)
        t = t.replacingOccurrences(of: #"\[[^\]]*\]|[(（][^()（）]*[)）]|〔[^〕]*〕|《[^》]*》|〈[^〉]*〉|"|“|”"#, with: " ", options: .regularExpression)
        var out: [String] = []
        for alt in t.split(whereSeparator: { ";；,，:".contains($0) }) {
            if let f = frame(String(alt), hw), !out.contains(f) { out.append(f) }
            if out.count == 2 { break }
        }
        let joined = out.joined(separator: "; ")
        return joined.count <= 48 ? joined : (out.first ?? "")
    }

    private enum Piece { case head(String), word(String), slot(String), gap }

    static let placeholders: Set<String> = [
        "v", "verb", "n", "noun", "obj", "object", "o", "sth", "sb", "something", "someone", "somebody", "adj", "adjective",
        "adv", "adverb", "adverbial", "clause", "that-clause", "wh-clause", "(that-)clause", "pronoun", "np", "noun phrase",
        "inf", "infinitive", "bare infinitive", "possessive", "det", "prep", "preposition", "complement", "...", "…",
        "명사", "목적어", "동사", "형용사", "부사", "절", "명사구", "대명사", "동사원형", "부사구", "전치사구", "형용사구"]
    static let functionWords: Set<String> = [
        "to", "for", "with", "at", "in", "on", "of", "from", "into", "onto", "about", "against", "by", "off", "out", "up", "down",
        "over", "away", "back", "after", "upon", "as", "be", "being", "been", "get", "got", "a", "an", "the", "one's", "oneself",
        "that", "not", "no", "it", "doing", "to do", "do", "-ing", "than", "like", "around", "through", "under", "between", "among",
        "without", "within", "before", "behind", "toward", "towards", "across", "along", "past", "forth", "apart", "aside", "together"]
    static let codeWords: Set<String> = ["V", "N", "ADJ", "ADV", "obj", "O", "NP", "sth", "sb", "S", "VP", "Adj", "Adv"]
    static let grammarVocabulary = #"(?i)(?<![A-Za-z])(etc|article|adverbial|countable|uncountable|uncount|count|mass|plural|singular|attributive|predicative|transitive|intransitive|passive|active|noun|verb|adjective|adverb|modifier|label|labels|usually|often|also|mainly|sense|fixed|proverb|idiom|phrase|subject|prefix|suffix|spelled|spelling|grammar|form|forms|used|use|esp|e\.g|only|cf|proper|plural)(?![A-Za-z])|가산|불가산|명사|동사|형용사|부사|목적어|전치사|복수|단수|주로|보통|수동|자동사|타동사|주어|형태|용법|쓰임|구문|예문|뜻|없음|보어|부정사|절"#

    private static func frame(_ alt: String, _ hw: String) -> String? {
        let stem = hw.count <= 4 ? hw : String(hw.prefix(hw.count - 1))
        func isHead(_ w: String) -> Bool {
            let l = w.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "'’.!?"))
            return hw.contains(" ") ? false : (l == hw || (l.hasPrefix(stem) && l.count <= hw.count + 3))
        }
        var pieces: [Piece] = []
        for raw in alt.components(separatedBy: "+") {
            let p = raw.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "'‘’.")))
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"\bto V\b"#, with: "to do", options: .regularExpression)
                .replacingOccurrences(of: #"\bV-ing\b"#, with: "doing", options: .regularExpression)
            if p.isEmpty { continue }
            let l = p.lowercased()
            if l == "v-ing" || l == "-ing" || l == "doing" { pieces.append(.word("doing")); continue }
            if l == "to v" || l == "to-infinitive" || l == "to infinitive" || l == "to do" { pieces.append(.word("to do")); continue }
            if placeholders.contains(l) {
                let hasHead = pieces.contains { if case .head = $0 { return true }; return false }
                pieces.append((l == "v" || l == "verb") && !hasHead ? .head(hw) : .gap); continue
            }
            let options = l.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
            if options.count > 1, options.contains(where: { placeholders.contains($0) || $0 == "-ing" }) { pieces.append(.gap); continue }
            if hasHangul(p) {
                guard p.count <= 12, !p.contains(" "), p.range(of: grammarVocabulary, options: .regularExpression) == nil else { return nil }
                pieces.append(.slot(p)); continue
            }
            guard p.range(of: grammarVocabulary, options: .regularExpression) == nil else { return nil }
            let words = p.split(separator: " ").map(String.init)
            guard words.count <= 6, !words.contains(where: { codeWords.contains($0) }) else { return nil }
            if hw.contains(" ") ? l.contains(hw) : words.contains(where: isHead) { pieces.append(.head(p)); continue }
            let closed = words.allSatisfy { w in w.split(separator: "/").allSatisfy { functionWords.contains($0.lowercased()) } }
            pieces.append(closed ? .word(p) : .slot(p))
        }
        // Trim gaps at the ends, fold repeated gaps.
        while case .gap? = pieces.first { pieces.removeFirst() }
        while case .gap? = pieces.last { pieces.removeLast() }
        var folded: [Piece] = []
        for p in pieces {
            if case .gap = p, case .gap? = folded.last { continue }
            folded.append(p)
        }
        guard folded.contains(where: { if case .head = $0 { return true }; return false }) else { return nil }
        // Something beyond the headword and articles.
        let extra = folded.contains { p in
            switch p {
            case .head(let s): return s.split(separator: " ").contains { !isHead(String($0)) && !["a", "an", "the"].contains($0.lowercased()) }
            case .word(let s): return !["a", "an", "the"].contains(s.lowercased())
            case .slot: return true
            case .gap: return false
            }
        }
        guard extra else { return nil }
        var out = ""
        var prevSlot = false
        for (i, p) in folded.enumerated() {
            let (text, slot): (String, Bool) = {
                switch p {
                case .head(let s): return (s, false)
                case .word(let s): return (s, false)
                case .slot(let s): return (s, true)
                case .gap: return ("…", false)
                }
            }()
            if i > 0 { out += (slot || prevSlot) ? " + " : " " }
            out += text
            prevSlot = slot
        }
        return out.count <= 40 ? out : nil
    }

    // MARK: Register

    /// A register as one of the dictionary's short labels (격식, 구어, 古, 미, 전문, …), several joined with " · ";
    /// "" for neutral, unlabeled, pipeline notes ("formal (internal)") and anything that is not a known label.
    public static func register(_ raw: String) -> String {
        let r = raw.trimmingCharacters(in: .whitespaces)
        guard !r.isEmpty, r.range(of: #"(?i)internal|unverified"#, options: .regularExpression) == nil else { return "" }
        let t = trimMeta(r).replacingOccurrences(of: #"[(（)）《》\[\]]"#, with: ",", options: .regularExpression)
        var out: [String] = []
        for seg in t.split(whereSeparator: { ",;:/".contains($0) }).flatMap({ $0.components(separatedBy: " or ") }) {
            var words = seg.lowercased().split(separator: " ").map(String.init)
            words.removeAll { ["mainly", "often", "especially", "usually", "chiefly", "sometimes", "also", "typically", "english", "usage", "use", "term", "a", "label", "mostly", "esp."].contains($0) }
            guard let label = registerLabels[words.joined(separator: " ")], !out.contains(label) else { continue }
            out.append(label)
        }
        return out.prefix(3).joined(separator: " · ")
    }

    static let registerLabels: [String: String] = [
        "formal": "격식", "격식": "격식", "polite or formal": "격식",
        "informal": "구어", "colloquial": "구어", "구어": "구어",
        "비격식": "비격식",
        "slang": "속어", "속어": "속어", "vulgar slang": "속어",
        "literary": "문어", "문어": "문어", "poetic": "문어",
        "archaic": "古", "고어": "古", "古": "古",
        "dated": "구식", "old-fashioned": "구식", "옛투": "구식",
        "figurative": "비유", "비유": "비유",
        "derogatory": "경멸", "disapproving": "경멸", "경멸": "경멸", "offensive": "경멸",
        "us": "미", "american": "미", "north american": "미", "미": "미", "미국": "미", "미국식": "미",
        "british": "영", "uk": "영", "영": "영", "영국": "영", "영국 영어": "영", "영국식": "영",
        "technical": "전문", "전문": "전문", "전문어": "전문",
        "humorous": "익살", "익살": "익살", "ironic": "익살",
        "euphemistic": "완곡", "완곡": "완곡", "완곡한 표현": "완곡",
        "dialect": "방언", "british dialect": "방언", "방언": "방언", "scottish": "스코", "australian": "호주",
        "law": "법률", "legal": "법률", "법률": "법률",
        "medical": "의학", "medicine": "의학", "의학": "의학",
        "music": "음악", "음악": "음악", "mathematics": "수학", "수학": "수학",
        "biology": "생물", "생물학": "생물", "zoology": "동물", "botany": "식물", "geology": "지질", "anatomy": "해부",
        "grammar": "문법", "historical": "역사", "history": "역사", "military": "군사", "군사": "군사",
    ]

    // MARK: Examples

    /// An example as shown, without pipeline markers; nil when the "example" is a pipeline note ("Exempt: …", "-").
    public static func example(_ ex: RefinedEntry.Example) -> RefinedEntry.Example? {
        var e = ex
        e.en = trimMetaParens(ex.en)
        e.ko = trimMetaParens(ex.ko)
        let en = e.en.trimmingCharacters(in: .whitespaces)
        if en.isEmpty || en == "-" || en.range(of: #"(?i)^exempt\b|gives no example|no example"#, options: .regularExpression) != nil { return nil }
        if e.ko == "-" { e.ko = "" }
        return e
    }

    /// Only the meta parentheticals ("(internal)", "(KE vt 1)"); sentences stay (for example sentences).
    static func trimMetaParens(_ s: String) -> String {
        var t = RefinedEntry.readerText(s)
        if let re = try? NSRegularExpression(pattern: parenPattern) {
            let ns = t as NSString
            var out = ""
            var last = 0
            for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                let piece = ns.substring(with: m.range)
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                if !isMeta(piece) { out += piece }
                last = m.range.location + m.range.length
            }
            out += ns.substring(from: last)
            t = out
        }
        return t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+([;:,.!?])"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: More senses

    /// One "More senses" line as {label, gloss, register}: the English phrase (or short English label) and its Korean,
    /// with source tags ("NOAD n 1b", "[KE vt 6]"), sense numbers and pipeline notes taken out and numbered parts
    /// ("1: …; 2: …") shown as ① ②. Nil when nothing a learner can use is left.
    public static func moreLine(_ m: RefinedEntry.MoreSense, headword: String) -> (label: String, gloss: String, register: String)? {
        var label = m.label.trimmingCharacters(in: .whitespaces)
        var gloss = m.gloss.trimmingCharacters(in: .whitespaces)
        var register = LearningText.register(m.register)
        // "NOAD phrase 'at fault' 1: A; 2: B": the number on the label starts a numbered gloss.
        if label.range(of: #"\s\d+$"#, options: .regularExpression) != nil, gloss.range(of: #"[;；]\s*\d+\s*:\s"#, options: .regularExpression) != nil {
            label = label.replacingOccurrences(of: #"\s\d+$"#, with: "", options: .regularExpression)
            gloss = "1: " + gloss
        }
        label = moreLabel(label)
        if label.isEmpty { gloss = stripLeadingTags(gloss) }
        if label.isEmpty || registerLabels[label.lowercased()] != nil, let split = splitLabel(gloss) {
            if !label.isEmpty { register = [register, registerLabels[label.lowercased()] ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
            label = moreLabel(split.label); gloss = split.rest
            if let r = registerLabels[label.lowercased()] { register = register.isEmpty ? r : register; label = "" }
        } else if let r = registerLabels[label.lowercased()] {
            register = register.isEmpty ? r : register; label = ""
        }
        // An English definition before the Korean ("instruct someone to do something — ~에게 …하도록 시키다").
        if let r = gloss.range(of: " — "), !hasHangul(String(gloss[..<r.lowerBound])), hasHangul(String(gloss[r.upperBound...])) {
            if label.isEmpty { label = moreLabel(String(gloss[..<r.lowerBound])) }
            gloss = String(gloss[r.upperBound...])
        }
        // A long English definition after the phrase ("death (cell/tissue): the permanent ending of …").
        if let cut = topLevelColon(label), label[cut...].split(separator: " ").count > 4 { label = tidy(String(label[..<cut])) }
        gloss = moreGloss(gloss)
        if label.isEmpty { label = pattern(m.pattern, headword: headword) }
        guard !gloss.isEmpty else { return nil }
        if label.count > 70 { label = String(label.prefix(68)) + "…" }
        return (label, gloss, register)
    }

    /// The first ": " outside brackets.
    static func topLevelColon(_ s: String) -> String.Index? {
        var depth = 0
        var i = s.startIndex
        while i < s.endIndex {
            let ch = s[i]
            if "([（〔".contains(ch) { depth += 1 } else if ")]）〕".contains(ch) { depth = max(0, depth - 1) }
            let next = s.index(after: i)
            if ch == ":", depth == 0, next < s.endIndex, s[next] == " " { return i }
            i = next
        }
        return nil
    }

    /// "phrase: X" / "X: 한국어" / "X = 한국어": the English part before the Korean.
    static func splitLabel(_ s: String) -> (label: String, rest: String)? {
        for sep in [": ", " = ", " — "] {
            guard let r = s.range(of: sep) else { continue }
            let head = String(s[..<r.lowerBound]), rest = String(s[r.upperBound...])
            if !hasHangul(head), head.range(of: "[A-Za-z]{2}", options: .regularExpression) != nil,
               !rest.trimmingCharacters(in: .whitespaces).isEmpty, head.count <= 90 { return (head, rest) }
        }
        return nil
    }

    static let labelNoise: Set<String> = [
        "noad", "ke", "n", "noun", "v", "verb", "vt", "vi", "adj", "adjective", "adv", "adverb", "prep", "preposition", "명사", "동사",
        "형용사", "부사", "숙어", "idiom", "idioms", "phr", "phrase", "phrases", "phrasal", "derivatives", "subsense", "bullet", "sense", "proverb"]

    static func moreLabel(_ raw: String) -> String {
        var t = raw.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
        var words = stripLeadingTags(t).split(separator: " ").map(String.init)
        if let w = words.last, w.range(of: #"^\d+[a-z]?\.?$|^[a-z]\.$"#, options: .regularExpression) != nil { words.removeLast() }
        t = trimMeta(words.joined(separator: " "))
        t = t.replacingOccurrences(of: #"^[‘'"“]([^‘’"“”]+)[’'"”]$"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"^[‘'"“]([^‘’"“”]+)[’'"”](\s)"#, with: "$1$2", options: .regularExpression)
        t = tidy(t)
        if t.hasPrefix("("), t.hasSuffix(")"), !t.dropFirst().contains("(") { t = String(t.dropFirst().dropLast()) }
        return labelNoise.contains(t.lowercased()) ? "" : t
    }

    /// Leading source tags, parts of speech and sense numbers: "NOAD n 1b", "KE vt 4", "KE1 숙어", "phr 1", "noun".
    static func stripLeadingTags(_ s: String) -> String {
        var words = s.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var removed = false
        while let w = words.first {
            let l = w.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":.,"))
            guard labelNoise.contains(l) || l.range(of: #"^\d+[a-z]?(-\d*[a-z]?)?$|^n\d+[a-z]?$|^[a-z]\.$|^(noad|ke)\d$|^[a-z]\d+$"#, options: .regularExpression) != nil else { break }
            // A bare letter or number opens a gloss only after a source tag ("NOAD 2b: …"), not on its own ("a. …").
            if !removed, !["noad", "ke"].contains(where: { l.hasPrefix($0) }), !labelNoise.contains(l) { break }
            words.removeFirst(); removed = true
        }
        if removed, let f = words.first, f == ":" { words.removeFirst() }
        var out = words.joined(separator: " ")
        if removed { out = out.replacingOccurrences(of: #"^:\s*"#, with: "", options: .regularExpression) }
        return out
    }

    static let circled = ["①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨"]

    static func moreGloss(_ raw: String) -> String {
        var t = raw.replacingOccurrences(of: #"\[[^\]]*(KE|NOAD)[^\]]*\]"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\[(no object|with obj|with object|with adverbial|count noun|mass noun|predicative|attributive|in plural|in singular)[^\]]*\]"#,
                                   with: " ", options: [.regularExpression, .caseInsensitive])
        // "어떤 상황에 놓인 — used after be, as in the KE example …": a meta tail after a dash goes on its own.
        let dashed = t.components(separatedBy: " — ")
        if dashed.count > 1 {
            t = ([dashed[0]] + dashed.dropFirst().filter { !isMetaSentence($0.replacingOccurrences(of: parenPattern, with: "", options: .regularExpression)) })
                .joined(separator: " — ")
        }
        t = trimMeta(RefinedEntry.readerText(t))
        // "1: A; 2: B" → "① A ② B".
        if t.range(of: #"^\s*1\s*:\s"#, options: .regularExpression) != nil,
           let re = try? NSRegularExpression(pattern: #"(?:^|[;；]\s*)(\d)\s*:\s*"#) {
            let ns = t as NSString
            var parts: [String] = []
            var last: (Int, Int)? = nil
            for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                if let (n, from) = last { parts.append((n - 1 < circled.count ? circled[n - 1] : "\(n).") + " " + ns.substring(with: NSRange(location: from, length: m.range.location - from)).trimmingCharacters(in: .whitespaces)) }
                last = (Int(ns.substring(with: m.range(at: 1))) ?? 1, m.range.location + m.range.length)
            }
            if let (n, from) = last { parts.append((n - 1 < circled.count ? circled[n - 1] : "\(n).") + " " + ns.substring(from: from).trimmingCharacters(in: .whitespaces)) }
            if parts.count > 1 { t = parts.joined(separator: " ") }
        }
        return tidy(t)
    }
}
