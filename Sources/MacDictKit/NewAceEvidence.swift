import Foundation

/// Use the locally supplied examples as evidence. A model's attribution alone is insufficient.
enum NewAceEvidence {
    /// A small set of expression headings from New Ace's 숙어 blocks, with the start of each gloss.
    /// A heading follows a block marker or a sentence break, not an example marker (▸).
    static func idioms(_ ke: [String], word: String) -> [String] {
        headings(ke, word: word).map(\.row)
    }

    static func idiomHomes(_ ke: [String], word: String) -> [Int] {
        headings(ke, word: word).map(\.home)
    }

    private static func headings(_ ke: [String], word: String) -> [(row: String, rank: Int, home: Int)] {
        let heading = try! NSRegularExpression(pattern: #"(?:숙어\s+|\(숙어\)\s*|[.!?。]\s+)([a-z(][A-Za-z ,;…\[\]’'()~-]{2,85}?)(?=\s*[가-힣〔①《『（〈＝【])"#)
        var choices = [(row: String, rank: Int, home: Int)]()
        var seen = Set<String>()
        for (index, source) in ke.enumerated() {
            guard let start = source.range(of: "숙어") else { continue }
            let text = String(source[start.lowerBound...])
            for match in heading.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                let after = text[range.upperBound...].prefix(240)
                let hasExample = after.prefix { !".。!?".contains($0) }.contains("▸")
                let exampleWords = Set(words(String(after.drop(while: { $0 != "▸" }).prefix(110))))
                let titles = String(text[range]).components(separatedBy: ";").map {
                    $0.trimmingCharacters(in: .whitespaces)
                        .replacingOccurrences(of: "a person's", with: "someone’s")
                }
                // Select the alternate actually illustrated, e.g. “out of” vs “from”.
                var title = titles[0]
                if hasExample {
                    for option in titles.dropFirst() where exampleWords.intersection(words(option)).count > exampleWords.intersection(words(title)).count {
                        title = option
                    }
                }
                let tokens = words(title)
                guard tokens.count >= 2, tokens.count <= 9, tokens.contains(word.lowercased()),
                      !seen.contains(title) else { continue }
                let gloss = String(after.prefix { !"▸.。!?".contains($0) })
                    .replacingOccurrences(of: #"《[^》]*》|『[^』]*』"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
                guard !gloss.hasPrefix("＝"), gloss.range(of: "[가-힣]", options: .regularExpression) != nil else { continue }
                var score = 8 - tokens.count
                if tokens.first == word.lowercased(), tokens.count == 2 {
                    score += 2
                    if ["up", "down", "away", "now", "back", "off", "out", "in", "on", "over", "through", "into", "after"].contains(tokens[1]) { score += 4 }
                }
                if title.contains("…") && tokens.count <= 4 { score += 3 }
                if hasExample { score += 3 + min(5, tokens.count - 2) }
                if after.prefix(25).contains("고어") || after.prefix(25).contains("속어") { score -= 5 }
                seen.insert(title)
                var row = title + " — " + String(gloss.prefix(76))
                if hasExample, let marker = after.firstIndex(of: "▸") {
                    let sample = after[after.index(after: marker)...].prefix { !"▸①②③④⑤⑥⑦⑧⑨⑩".contains($0) }
                    if let ko = sample.firstIndex(where: { ("가"..."힣").contains($0) }) {
                        let stop = sample[ko...].firstIndex { ".!?。".contains($0) }
                        let end = stop.map { sample.index(after: $0) } ?? sample.endIndex
                        let pair = sample[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
                        if pair.count <= 145, pair.range(of: "[A-Za-z]", options: .regularExpression) != nil,
                           stop != nil || sample.endIndex < after.endIndex || after.count < 240 {
                            row += " ▸ " + pair
                        }
                    }
                }
                choices.append((row, score, index + 1))

                // Numbered idiom subsenses can introduce a distinct English complement
                // after a bilingual example, as in “②〔…과〕 마찬가지로〔with …〕”.
                guard gloss.hasPrefix("①") else { continue }
                let next = text[range.upperBound...].prefix(480)
                let continuation = #"^.*?①[^①②]*?②([^▸.。!?①-⑳]{1,70}?)〔([a-z]+(?: [a-z]+)?)\s*…〕"#
                let raw = String(next)
                if let m = try? NSRegularExpression(pattern: continuation).firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
                   let meaning = Range(m.range(at: 1), in: raw), let complement = Range(m.range(at: 2), in: raw) {
                    let sub = title + " " + raw[complement] + " …"
                    let ko = raw[meaning].trimmingCharacters(in: .whitespaces)
                    if ko.range(of: "[가-힣]", options: .regularExpression) != nil, seen.insert(sub).inserted {
                        choices.append((sub + " — " + ko, score + 1, index + 1))
                    }
                }
            }
        }
        return Array(choices.sorted { $0.rank > $1.rank }.prefix(8))
    }

    private static func words(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// "about[round] the child" is a choice of words. Bracketed phrases following a space
    /// can be dropped or included. Limit expansion even on malformed or deeply annotated input.
    private static func variants(_ text: String) -> [String] {
        var forms = [text]
        for _ in 0..<3 {
            var expanded = [String]()
            for form in forms {
                guard let range = form.range(of: #"\[[^\[\]]{1,60}\]"#, options: .regularExpression) else {
                    expanded.append(form); continue
                }
                let before = String(form[..<range.lowerBound]), after = String(form[range.upperBound...])
                expanded.append(before + after)
                let alt = form[range].dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                let prefix = before.lastIndex(of: " ").map { String(before[...$0]) } ?? ""
                for choice in alt.components(separatedBy: " or ").prefix(3) where !choice.hasPrefix("＝") {
                    expanded.append(prefix + choice + after)
                }
            }
            if expanded == forms { break }
            forms = Array(expanded.prefix(16))
        }
        return forms
    }

    /// 2 = verbatim apart from typography, 1 = a fragment with context or possessive filled in.
    private static func grade(_ text: String, against sentence: [String], paired: Bool = false) -> Int {
        let tokens = words(text)
        guard !tokens.isEmpty else { return 0 }
        if tokens == sentence { return 2 }
        var pattern = tokens
        if let i = pattern.indices.first(where: { pattern[$0] == "one" && $0 + 1 < pattern.count && pattern[$0 + 1] == "s" }) {
            pattern.replaceSubrange(i...i + 1, with: ["<possessive>"])
        }
        guard pattern.count >= 2, pattern.count <= sentence.count else { return 0 }
        for start in 0...(sentence.count - pattern.count) {
            if pattern.enumerated().allSatisfy({ i, token in
                let value = sentence[start + i]
                // Accept an inflected opening verb only when the paired Korean is independently verified.
                if paired, i == 0, token.count >= 3 {
                    let stem = token.hasSuffix("e") ? String(token.dropLast()) : token
                    if [token + "s", token + "es", stem + "ed", stem + "ing"].contains(value) { return true }
                }
                return token == value || (token == "<possessive>" && ["my", "your", "his", "her", "its", "our", "their"].contains(value))
            }) { return 1 }
        }
        return 0
    }

    static func example(en: String, ko: String, claim: String, why: String, original: String,
                        sources: RewriteSources, units: [FastRewrite.Unit]? = nil) -> [String: Any] {
        let sentence = words(en)
        var best = 0, source = "new", translation = "", keGrade = 0, keLength = 0
        let noadUnits = units ?? FastRewrite(word: "", sources: RewriteSources(ke: [], noad: sources.noad)).units
        for unit in noadUnits {
            guard let colon = unit.text.range(of: ": ") else { continue }
            for (index, part) in unit.text[colon.upperBound...].components(separatedBy: " | ").enumerated() {
                let candidate = part.replacingOccurrences(of: #"^(?:\[[^\]]+\]|\([^)]+\))\s*:?\s*"#, with: "", options: .regularExpression)
                let rank = grade(candidate, against: sentence)
                if rank > best {
                    best = rank
                    source = unit.ref + " ex" + String(index + 1)
                }
            }
        }
        // NOAD puts idioms and phrasal verbs after the numbered units. Require the
        // whole example at a source delimiter, never a substring of a definition.
        if best < 2, sentence.count >= 3 {
            for entry in sources.noad {
                guard let heading = entry.range(of: #"\b(?:PHRASES|PHRASAL VERBS)\b"#, options: .regularExpression) else { continue }
                let tail = entry[heading.upperBound...]
                let end = tail.range(of: #"\b(?:DERIVATIVES|ORIGIN)\b"#, options: .regularExpression)?.lowerBound ?? tail.endIndex
                let chunks = tail[..<end].components(separatedBy: ": ").dropFirst()
                if chunks.contains(where: { chunk in
                    chunk.components(separatedBy: " | ").contains { fragment in
                        let tokens = words(fragment)
                        return tokens == sentence || (tokens.starts(with: sentence) &&
                            words(String(fragment.prefix { !".!?".contains($0) })) == sentence)
                    }
                }) {
                    best = 2
                    source = "NOAD phrase"
                    break
                }
            }
        }
        for entry in sources.ke {
            for raw in entry.split(separator: "▸", omittingEmptySubsequences: false).dropFirst() {
                // Register tags may precede the Korean, and long alternatives can include punctuation.
                let part = String(raw).replacingOccurrences(of: #"《[^》]*》|〔[^〕]*〕|\[＝[^\]]*\]"#, with: "", options: .regularExpression)
                guard let start = part.firstIndex(where: { ("가"..."힣").contains($0) }) else { continue }
                var boundary = start
                if let opener = part[..<start].last, "(（〈[".contains(opener) { boundary = part.index(before: start) }
                let fragment = String(part[..<boundary]).trimmingCharacters(in: .whitespaces)
                let korean = String(part[boundary...]).trimmingCharacters(in: .whitespacesAndNewlines)
                let end = korean.firstIndex { ".!?。".contains($0) }
                let pair = end.map { String(korean[...$0]) } ?? korean
                let paired = !original.isEmpty && original != "-" && words(original) == words(pair)
                let forms = variants(fragment)
                var rank = forms.map { grade($0, against: sentence, paired: paired) }.max() ?? 0
                // Optional context is often printed as “keep to the right side (of a road)”.
                // Preserve its distinctive stem, which outranks “the right side” alone.
                var length = words(fragment).count
                if rank == 0, let bracket = fragment.range(of: " (") {
                    let stem = String(fragment[..<bracket.lowerBound])
                    length = words(stem).count
                    if length >= 3 && grade(stem, against: sentence) > 0 { rank = 1 }
                }
                guard rank > 0 else { continue }
                // A short collocation inside an independently sourced sentence is insufficient
                // evidence that the whole example or its translation came from New Ace.
                if rank == 1 && !paired && (best == 2 || length * 2 < sentence.count) { continue }
                if rank > best { best = rank; source = "KE" }
                guard rank > keGrade || (rank == keGrade && (length > keLength || (length == keLength && words(pair) == words(ko)))) else { continue }
                keGrade = rank
                keLength = length
                translation = pair.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if best == 1 { source += RewriteCoverage.isFragment(en) ? " (edited)" : " (completed)" }
        let reused = words(translation) == words(ko)
        let koSource = translation.isEmpty ? "new" : (reused ? "KE (reused)" : "KE (edited)")
        let alternatives = translation.isEmpty ? [] : [["ko": translation, "source": "KE"]]
        return ["en": en, "ko": ko, "en_source": source, "ko_source": koSource, "why": why,
                "ko_alternatives": alternatives]
    }
}
