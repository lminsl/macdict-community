import Foundation

/// A phrase a dictionary keeps inside another word's entry ("give up" in give's Phrasal verbs):
/// NOAD's `.subEntry` (lemma in `.l`), Korean–English's `.idmsec` (lemma in `.idm`).
/// Found by reading the entry's HTML; nothing about the entry is stored.
public struct PhraseSection: Sendable, Equatable {
    /// Position among the entry's phrase elements (`.subEntry, .idmsec` in document order), so the
    /// web view can find the same element.
    public var index: Int
    /// The lemma as the dictionary prints it ("give up").
    public var lemma: String
    /// The block it sits in, as a title: "Phrasal verbs", "Phrases", "Idioms".
    public var blockTitle: String
    /// Other phrases in the same block, in entry order (at most `siblingLimit`).
    public var siblings: [String]
    /// The section is only a pointer to another entry (Korean–English "look forward to … ☞ LOOK숙어").
    public var isCrossReference: Bool = false
    /// Found by a shorter form of the phrase ("make up for" → the "make up" section).
    public var isPartial: Bool = false

    public static let siblingLimit = 6

    public init(index: Int, lemma: String, blockTitle: String, siblings: [String], isCrossReference: Bool = false, isPartial: Bool = false) {
        self.index = index; self.lemma = lemma; self.blockTitle = blockTitle; self.siblings = siblings
        self.isCrossReference = isCrossReference; self.isPartial = isPartial
    }
}

public enum PhraseFinder {
    /// The one-line banner for a longer phrase framed by a shorter section ("make up for" → make up in make):
    /// the page is the section's own; the typed phrase is only mentioned. Parts are split so the UI can bold the lemma.
    public static func partialBanner(lemma: String, host: String, typed: String) -> (lead: String, headword: String, tail: String) {
        ("Showing ", lemma, " in the entry for \(host). You searched “\(typed)”.")
    }

    /// The phrase a lookup is about, when the entry that opens is another (host) word's entry:
    /// "give up" typed → give; "gave up" → give up in give. Nil for a phrase that is its own entry.
    public static func phrase(query: String, resolution: Resolution?, entryHeadword: String) -> String? {
        let host = TextNormalization.foldedKey(entryHeadword)
        var candidates: [String] = []
        if let r = resolution, r.headword.contains(" ") { candidates.append(r.headword) }
        let q = TextNormalization.phraseQuery(query)
        if q.contains(" ") { candidates.append(q) }
        for c in candidates where TextNormalization.foldedKey(c) != host && !host.contains(" ") { return c }
        return nil
    }

    /// Every phrase element of an entry, in document order: (lemma, block title). NOAD's derivatives
    /// ("runnable" in run) are `.subEntry` items too, but they are words, not phrases: left out (the web view skips them as well).
    public static func phraseElements(html: String) -> [(lemma: String, block: String)] {
        elements(html: html).map { ($0.lemma, $0.block) }
    }

    /// Phrase elements with whether each is only a ☞ cross-reference to another entry.
    public static func elements(html: String) -> [(lemma: String, block: String, isCrossReference: Bool)] {
        guard let re = try? NSRegularExpression(pattern: #"<(span|div)\b[^>]*class="(subEntry|idmsec)[ "]"#) else { return [] }
        let ns = html as NSString
        let starts = re.matches(in: html, range: NSRange(location: 0, length: ns.length)).map(\.range.location)
        let marks = blockMarks(in: ns)
        var out: [(String, String, Bool)] = []
        for (n, start) in starts.enumerated() {
            let block = marks.last { $0.at < start }?.title ?? "Phrases"
            guard block != derivativesTitle else { continue }
            var end = n + 1 < starts.count ? starts[n + 1] : ns.length
            end = min(end, start + 6000)
            var body = ns.substring(with: NSRange(location: start, length: end - start))
            // The next part-of-speech block ends a section that is the last of its phrase block.
            if let g = body.range(of: #"class="(gramb|etym|t_derivatives|t_phrases|t_phrasalVerbs)"#, options: .regularExpression) {
                body = String(body[..<g.lowerBound])
            }
            let crossRef = body.contains("class=\"xrg") && !hasOwnSense(body)
            out.append((lemmaText(in: html, after: start), block, crossRef))
        }
        return out
    }

    /// Whether a phrase section carries its own meaning (a definition or a translation that is not just "숙어" after ☞).
    static func hasOwnSense(_ body: String) -> Bool {
        if body.contains("class=\"df") || body.contains("class=\"sn") || body.contains("class=\"ex") { return true }
        guard let xr = body.range(of: "class=\"xrg") else { return true }
        // A translation before the ☞ pointer is the section's own meaning.
        return String(body[..<xr.lowerBound]).contains("class=\"trans")
    }

    /// The section of `html` for `phrase`, if the entry keeps that phrase as its own section.
    public static func find(_ phrase: String, html: String) -> PhraseSection? {
        let elements = elements(html: html)
        guard !elements.isEmpty else { return nil }
        if let s = find(phrase, elements: elements) { return s }
        // "make up for" where the entry only keeps "make up": the longest shorter phrase (two words at least).
        var words = normalize(phrase).split(separator: " ").map(String.init)
        while words.count >= 3 {
            words.removeLast()
            if var s = find(words.joined(separator: " "), elements: elements) { s.isPartial = true; return s }
        }
        return nil
    }

    static func find(_ phrase: String, elements: [(lemma: String, block: String, isCrossReference: Bool)]) -> PhraseSection? {
        let want = normalize(phrase)
        guard !want.isEmpty else { return nil }
        let wantLoose = normalize(phrase, dropPlaceholders: true)
        func exact(_ lemma: String) -> Bool { variants(of: lemma).contains { normalize($0) == want } }
        // "give something up" ≈ "give up": a lemma without placeholders first, then one with them.
        func loose(_ lemma: String, plainOnly: Bool) -> Bool {
            variants(of: lemma).contains { v in
                normalize(v, dropPlaceholders: true) == wantLoose && (!plainOnly || normalize(v) == normalize(v, dropPlaceholders: true))
            }
        }
        let index = elements.firstIndex { exact($0.lemma) }
            ?? elements.firstIndex { loose($0.lemma, plainOnly: true) }
            ?? elements.firstIndex { loose($0.lemma, plainOnly: false) }
        guard let i = index else { return nil }
        let block = elements[i].block
        // The nearest phrases of the same block, nearest first on either side, shown in entry order.
        var picked: [(Int, String)] = []
        var seen: Set<String> = [want]
        for d in 1..<max(2, elements.count) {
            for j in [i - d, i + d] where j >= 0 && j < elements.count && elements[j].block == block {
                let name = displayLemma(elements[j].lemma)
                let key = normalize(name)
                guard !name.isEmpty, !seen.contains(key), picked.count < PhraseSection.siblingLimit else { continue }
                seen.insert(key)
                picked.append((j, name))
            }
            if picked.count >= PhraseSection.siblingLimit { break }
        }
        return PhraseSection(index: i, lemma: displayLemma(elements[i].lemma), blockTitle: block,
                             siblings: picked.sorted { $0.0 < $1.0 }.map(\.1), isCrossReference: elements[i].isCrossReference)
    }

    /// The lemma as a short name: "give ... away/give away ..." → "give away"; "give oneself up, give up oneself" → the first.
    public static func displayLemma(_ lemma: String) -> String {
        let parts = lemma.split(whereSeparator: { ",;/|".contains($0) }).map { p -> String in
            p.split(whereSeparator: { $0.isWhitespace }).filter { $0 != "…" && $0 != "..." && $0 != "~" }.joined(separator: " ")
        }.filter { !$0.isEmpty }
        return parts.first ?? clean(lemma)
    }

    /// "give oneself up, give up oneself" → both spellings.
    static func variants(of lemma: String) -> [String] {
        lemma.split(whereSeparator: { ",;|/".contains($0) }).map(String.init) + [lemma]
    }

    static let placeholders: Set<String> = ["someone", "something", "oneself", "one's", "sb", "sth", "somebody", "a", "an", "the", "it", "…", "...", "~"]

    /// Lowercased, brackets and dashes dropped, spaces collapsed. With `dropPlaceholders`, "give something up" ≈ "give up".
    public static func normalize(_ s: String, dropPlaceholders: Bool = false) -> String {
        var t = s.lowercased().replacingOccurrences(of: "’", with: "'")
        for c in ["(", ")", "[", "]", "〔", "〕", "“", "”", "\"", "—", "–"] { t = t.replacingOccurrences(of: c, with: " ") }
        var words = t.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if dropPlaceholders { words = words.filter { !placeholders.contains($0) } }
        return words.joined(separator: " ")
    }

    static func clean(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Text of the first `.l` / `.idm` span after `start`, nested tags stripped.
    static func lemmaText(in html: String, after start: Int) -> String {
        let ns = html as NSString
        let window = NSRange(location: start, length: min(4000, ns.length - start))
        guard let re = try? NSRegularExpression(pattern: #"<span\b[^>]*class="(l|idm)[ "][^>]*>"#),
              let m = re.firstMatch(in: html, range: window) else { return "" }
        var depth = 1
        var i = m.range.location + m.range.length
        var text = ""
        let tag = try? NSRegularExpression(pattern: #"<(/?)span\b[^>]*>"#)
        while depth > 0, i < ns.length {
            guard let t = tag?.firstMatch(in: html, range: NSRange(location: i, length: ns.length - i)) else { break }
            text += ns.substring(with: NSRange(location: i, length: t.range.location - i))
            depth += ns.substring(with: t.range(at: 1)) == "/" ? -1 : 1
            i = t.range.location + t.range.length
        }
        return decodeEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every phrase-block opening in the entry, in document order.
    static func blockMarks(in ns: NSString) -> [(at: Int, title: String)] {
        var out: [(at: Int, title: String)] = []
        for (needle, title) in blockNeedles {
            var r = NSRange(location: 0, length: ns.length)
            while true {
                let f = ns.range(of: needle, options: [], range: r)
                guard f.location != NSNotFound else { break }
                out.append((f.location, title))
                r = NSRange(location: f.location + f.length, length: ns.length - f.location - f.length)
            }
        }
        return out.sorted { $0.at < $1.at }
    }

    static let blockNeedles: [(String, String)] = [("t_phrasalVerbs", "Phrasal verbs"), ("t_phrases", "Phrases"),
                                                   ("class=\"idmb", "Phrases and idioms"), ("t_derivatives", derivativesTitle)]

    /// The nearest phrase block opened before `start`.
    static func blockTitle(in html: String, before start: Int) -> String {
        let head = (html as NSString).substring(to: start)
        let marks: [(String, String)] = [("t_phrasalVerbs", "Phrasal verbs"), ("t_phrases", "Phrases"), ("class=\"idmb", "Phrases and idioms"),
                                         ("t_derivatives", derivativesTitle)]
        var best: (Int, String)? = nil
        for (needle, title) in marks {
            if let r = head.range(of: needle, options: .backwards) {
                let at = head.distance(from: head.startIndex, to: r.lowerBound)
                if best == nil || at > best!.0 { best = (at, title) }
            }
        }
        return best?.1 ?? "Phrases"
    }

    static let derivativesTitle = "Derivatives"

    static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&#39;", with: "'")
    }
}
