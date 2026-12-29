import Foundation

/// Facts read off a record for the rail and the homonym switcher. Pure text parsing;
/// the entry HTML itself is never changed.
public enum EntryMetadata {
    /// Homonym number from the start of the plain text ("bear 1 | bɛər | …" → 1).
    public static func homonymNumber(plainText: String, headword: String) -> Int? {
        let head = String(plainText.prefix(120))
        var cleanedHead = head
        cleanedHead.removeAll { TextNormalization.headwordNoise.contains($0) }
        var cleanedHW = headword.replacingOccurrences(of: #"\s*[\(（][^\)）]*[\)）]"#, with: "", options: .regularExpression)
        cleanedHW.removeAll { TextNormalization.headwordNoise.contains($0) }
        cleanedHW = cleanedHW.trimmingCharacters(in: .whitespaces)
        guard !cleanedHW.isEmpty else { return nil }
        let folded = TextNormalization.foldText(cleanedHead)
        let foldedHW = TextNormalization.foldText(cleanedHW)
        guard folded.hasPrefix(foldedHW) else { return nil }
        let rest = folded.dropFirst(foldedHW.count)
        // Optional hanja parenthetical: "먹다 1" or "학교 (學校) 2".
        let pattern = #"^(?:\s*[\(（][^\)）]*[\)）])?\s+(\d{1,2})(?=\s|$|\|)"#
        guard let r = rest.range(of: pattern, options: .regularExpression) else { return nil }
        let digits = rest[r].filter(\.isNumber)
        return Int(digits)
    }

    /// Part-of-speech labels in document order, from elements carrying a `d:pos` attribute
    /// (all three dictionaries mark them that way). Returns raw label text ("noun", "동사, 자동사").
    public static func partsOfSpeech(html: String) -> [String] {
        guard !html.isEmpty else { return [] }
        var labels: [String] = []
        let ns = html as NSString
        let regex = try! NSRegularExpression(pattern: #"<[a-z]+[^>]*\sd:pos="\d+"[^>]*>"#, options: [.caseInsensitive])
        for m in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let start = m.range.location + m.range.length
            let window = ns.substring(with: NSRange(location: start, length: min(300, ns.length - start)))
            // Label ends at the namespace terminator <d:pos> or after the first closing span pair.
            let ends = ["<d:pos", "</span></span>", "d:pos=\""].compactMap { window.range(of: $0)?.lowerBound }
            var label = ends.min().map { String(window[..<$0]) } ?? window
            label = label.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            label = label.trimmingCharacters(in: .whitespacesAndNewlines)
            labels.append(label)
        }
        return labels
    }

    /// Short rail label for a POS ("noun" stays "noun" for English; Korean–English 명사 → "n.").
    public static func shortPOS(_ raw: String, dictionary: DictionaryID) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        switch dictionary {
        case .english:
            let first = t.split(separator: " ").first.map(String.init) ?? t
            return first.lowercased()
        case .koreanEnglish:
            let map: [(String, String)] = [
                ("조동사", "aux."), ("대명사", "pron."), ("명사", "n."), ("타동사", "v."), ("자동사", "v."), ("동사", "v."),
                ("형용사", "adj."), ("부사", "adv."), ("전치사", "prep."), ("접속사", "conj."), ("감탄사", "int."),
                ("관사", "art."), ("접두사", "pref."), ("접미사", "suf."), ("약어", "abbr."),
            ]
            for (k, v) in map where t.hasPrefix(k) { return v }
            if t.unicodeScalars.allSatisfy({ $0.isASCII }) { return t.lowercased() }
            return t.split(separator: ",").first.map { String($0) }
        case .korean:
            return t.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) }
        }
    }

    /// Distinct short POS labels with the index of the `d:pos` element where each first appears.
    public static func posSections(html: String, dictionary: DictionaryID) -> [(label: String, elementIndex: Int)] {
        var seen = Set<String>()
        var out: [(String, Int)] = []
        for (i, raw) in partsOfSpeech(html: html).enumerated() {
            guard let s = shortPOS(raw, dictionary: dictionary), !seen.contains(s) else { continue }
            seen.insert(s)
            out.append((s, i))
        }
        return out
    }

    /// A few words that tell homonyms apart ("carry the weight of", "곰").
    public static func shortGloss(plainText: String, headword: String = "", maxLength: Int = 24) -> String {
        var full = plainText.replacingOccurrences(of: "\n", with: " ")
        // Length and stress marks never belong in a gloss ("시ː작 명사…" would defeat the headword strip).
        full.removeAll { $0 == "ː" || $0 == "ˈ" || $0 == "ˌ" }
        // Korean–English: "[주요 어의: I 낳다II 받치다, 견디다 …]" (or "[주요어의 I 잡다 A (획득하다) …]")
        // is the best summary; keep the first sense, before any A/B outline marker.
        if let r = full.range(of: #"\[주요\s*어의:?\s*I\s*([^I\]]+)"#, options: .regularExpression) {
            var inner = full[r].replacingOccurrences(of: #"^\[주요\s*어의:?\s*I\s*"#, with: "", options: .regularExpression)
            if let m = inner.range(of: #"\s[A-H](?=\s|[（(])|\s*[（(]"#, options: .regularExpression), m.lowerBound > inner.startIndex {
                inner = String(inner[..<m.lowerBound])
            }
            return clip(inner, maxLength)
        }
        var t = full
        // Header: "fault | fɔːlt | 명사…" → after the second bar (pronunciation), when it is near the start.
        let bars = t.indices.filter { t[$0] == "|" }
        if bars.count >= 2, t.distance(from: t.startIndex, to: bars[1]) < 90 {
            t = String(t[t.index(after: bars[1])...])
        } else if !headword.isEmpty {
            // "먹다 3 동사(타동사) …" → drop the headword and homonym number.
            let hw = NSRegularExpression.escapedPattern(for: headword)
            t = t.replacingOccurrences(of: "^\\s*\(hw)\\S*\\s*(?:\\d{1,2}\\s)?", with: "", options: .regularExpression)
        }
        // Start after the first sense marker (1. / 1 / ①) when it is near the start.
        if let r = t.range(of: #"(?<![\d.])1\.(?!\d)|(?:^|\s)1(?=\s)|①"#, options: .regularExpression),
           t.distance(from: t.startIndex, to: r.lowerBound) < 120 {
            let after = String(t[r.upperBound...])
            if after.trimmingCharacters(in: .whitespaces).count > 1 { t = after }
        }
        // Drop bracketed grammar notes and leading part-of-speech words.
        t = dropBrackets(t)
        // Leading punctuation, part-of-speech words with sense numbers ("동사 .타동사1. 하다" → "하다")
        // and dotted abbreviations ("S.E.T. selective employment tax").
        for _ in 0..<3 {
            t = t.replacingOccurrences(of: #"^[\s.,;:·∙]+"#, with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: #"^\s*(?:(?:noun|verb|adjective|adverb|abbreviation|exclamation|preposition|conjunction|pronoun|명사|동사|형용사|부사|자동사|타동사|대명사|감탄사|조동사|의존 명사|보조 동사)\s*(?:\d{1,2}\.(?!\d))?[\s,]*)+"#, with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: #"^\d{1,2}\.(?!\d)\s*"#, with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: #"^(?:[A-Za-z]\.){2,}\s*"#, with: "", options: .regularExpression)
        }
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        t = t.replacingOccurrences(of: #"\s+([,，])"#, with: "$1", options: .regularExpression)
        // Cross-reference tails ("높은 cf. HIGH", "활 cf") are not part of the meaning.
        if let r = t.range(of: #"\s+cf\b"#, options: .regularExpression) { t = String(t[..<r.lowerBound]) }
        // Stop at the first strong separator.
        if let r = t.range(of: #"[;:.▸|]|\s2\.?\s|②"#, options: .regularExpression), r.lowerBound > t.startIndex {
            t = String(t[..<r.lowerBound])
        }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "①②③④⑤ ").union(.whitespaces))
        // A single letter says nothing (abbreviation entries); show no gloss rather than noise.
        if t.count <= 1 && !TextNormalization.containsHangul(t) { return "" }
        return clip(t, maxLength)
    }

    /// Bracketed notes removed, innermost first. Nothing is put in their place, so
    /// "이성(異性)의" becomes "이성의", not "이성 의"; whitespace is collapsed afterwards.
    static func dropBrackets(_ s: String) -> String {
        var t = s
        for _ in 0..<3 {
            t = t.replacingOccurrences(of: #"[\[［〈《〔\(（{【][^\[［〈《〔\(（{【\]］〉》〕\)）}】]*[\]］〉》〕\)）}】]"#, with: "", options: .regularExpression)
        }
        return t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// The rail gloss for one part-of-speech section of a record (`elementIndex` = which `d:pos`
    /// element it starts at; nil = the whole entry). Read from the section's own first definition
    /// element (`d:def`, or Korean–English's translation group), so a noun row never shows the
    /// verb's meaning and examples (“얼굴에 여드름이 ∼”) never stand in for a definition.
    public static func gloss(for record: DictionaryRecord, elementIndex: Int?, maxLength: Int = 24) -> String {
        let html = record.html
        if record.dictionary == .koreanEnglish, elementIndex == nil || elementIndex == 0,
           record.plainText.range(of: #"\[주요\s*어의"#, options: .regularExpression) != nil {
            return shortGloss(plainText: record.plainText, headword: record.entryHeadword, maxLength: maxLength)
        }
        let start = posElementOffset(html: html, index: elementIndex ?? 0) ?? html.range(of: "<body")?.upperBound ?? html.startIndex
        // Only this section: up to the next part-of-speech section, never borrowing the next one's definition.
        let sections = posSections(html: html, dictionary: record.dictionary).map(\.elementIndex)
        let next = sections.first { $0 > (elementIndex ?? 0) }.flatMap { posElementOffset(html: html, index: $0) } ?? html.endIndex
        let marker = record.dictionary == .koreanEnglish ? #"<span[^>]*class="(?:trgg|trg)[ "]"# : #"<span[^>]*(?:\sd:def="1"|class="df[ "])"#
        guard start < next, let open = html.range(of: marker, options: .regularExpression, range: start..<next),
              let tagEnd = html[open.upperBound...].firstIndex(of: ">") else {
            return shortGloss(plainText: record.plainText, headword: record.entryHeadword, maxLength: maxLength)
        }
        var text = elementText(html, from: html.index(after: tagEnd))
        // Korean–English: grammar labels inside the group ([불], 《보통 one's fault》) say nothing about meaning.
        text = dropBrackets(text).trimmingCharacters(in: .whitespaces)
        text = text.replacingOccurrences(of: #"\s+([,，.])"#, with: "$1", options: .regularExpression)
        if let r = text.range(of: #"[;:▸|]|\.(?:\s|$)|(?<=[가-힣])\.(?=[가-힣])"#, options: .regularExpression), r.lowerBound > text.startIndex {
            text = String(text[..<r.lowerBound])
        }
        // Trailing cross-reference markers (활 cf, …⇒, ＝) point elsewhere and say nothing here.
        if let r = text.range(of: #"\s+cf\b"#, options: .regularExpression), r.lowerBound > text.startIndex { text = String(text[..<r.lowerBound]) }
        text = text.replacingOccurrences(of: #"[\s,]*(?:⇒|＝|→)\s*$"#, with: "", options: .regularExpression)
        let cleaned = clip(text, maxLength)
        return cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ",;… ")).count >= 1 ? cleaned : shortGloss(plainText: record.plainText, headword: record.entryHeadword, maxLength: maxLength)
    }

    /// Where the `index`-th element carrying `d:pos` starts.
    static func posElementOffset(html: String, index: Int) -> String.Index? {
        let regex = try! NSRegularExpression(pattern: #"<[a-z]+[^>]*\sd:pos="\d+"[^>]*>"#, options: [.caseInsensitive])
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        guard index < matches.count else { return nil }
        return Range(matches[index].range, in: html)?.lowerBound
    }

    /// Text of the element whose content starts at `from`, up to its own closing tag
    /// (nested spans balanced) or the `<d:def>` end marker; tags dropped without adding spaces.
    static func elementText(_ html: String, from: String.Index) -> String {
        var depth = 0
        var i = from
        var out = ""
        while i < html.endIndex {
            if html[i] == "<" {
                let rest = html[i...]
                if rest.hasPrefix("<d:def"), depth == 0 { break }
                if rest.hasPrefix("</d:") {
                    // Dictionary markers (</d:def>, </d:pos>) do not nest with the spans.
                } else if rest.hasPrefix("</") {
                    if depth == 0 { break }
                    depth -= 1
                } else if !rest.hasPrefix("<d:") {
                    let close = rest.firstIndex(of: ">") ?? html.endIndex
                    if close > i, html[html.index(before: close)] != "/" { depth += 1 }
                }
                guard let close = rest.firstIndex(of: ">") else { break }
                i = html.index(after: close)
                continue
            }
            out.append(html[i])
            i = html.index(after: i)
        }
        return out.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"")
    }

    static func clip(_ s: String, _ n: Int) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
        guard t.count > n else { return t }
        let cut = t.prefix(n)
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > n / 2 {
            return String(cut[..<space]).trimmingCharacters(in: CharacterSet(charactersIn: ", ")) + "…"
        }
        return String(cut) + "…"
    }

    /// Hanja shown next to a Korean headword: "學校" from rawHeadword.
    public static func hanja(for record: DictionaryRecord) -> String? {
        let raw = record.rawHeadword
        if raw.unicodeScalars.contains(where: TextNormalization.isCJKIdeograph) && !TextNormalization.containsHangul(raw) {
            return raw
        }
        if let r = record.headword.range(of: #"[\(（]([^\)）]+)[\)）]"#, options: .regularExpression) {
            let inner = record.headword[r].dropFirst().dropLast()
            if inner.unicodeScalars.contains(where: TextNormalization.isCJKIdeograph) { return String(inner) }
        }
        // Records reached through a derived word (시작하다 → 시작) carry the hanja only in the text:
        // "시ː작 (始作) 명사…".
        let head = String(record.plainText.prefix(40))
        if TextNormalization.containsHangul(record.entryHeadword),
           let r = head.range(of: #"^\S+\s*(?:\d{1,2}\s*)?[\(（]([^\)）]+)[\)）]"#, options: .regularExpression) {
            let inner = head[r].drop { $0 != "(" && $0 != "（" }.dropFirst().dropLast()
            if !inner.isEmpty, inner.unicodeScalars.allSatisfy({ TextNormalization.isCJKIdeograph($0) || $0 == "·" }) { return String(inner) }
        }
        return nil
    }
}
