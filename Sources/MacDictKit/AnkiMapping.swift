import Foundation

/// Default mapping for the standard Anki Basic note type.
/// Kept in ~/Library/Application Support/MacDict Community/anki.json so field names can change without a rebuild.
public struct AnkiConfig: Codable, Sendable, Equatable {
    public var endpoint = "http://127.0.0.1:8765"
    public var deck = "Default"
    public var modelName = "Basic"
    /// Field that holds the front ("sample (N2)").
    public var frontField = "Front"
    /// Field for the part of speech and sense label.
    public var categoryField = ""
    /// Field that holds the back (definition, context, source).
    public var backField = "Back"
    /// Put the sense label ("noun 2") into `categoryField`. Off: the field stays empty.
    public var fillCategory = false
    public var tags = ["macdict"]
    /// Production cards (definition/context → word) use the same note type with front and back swapped.
    public var productionTag = "macdict::production"

    public init() {}

    /// Every key is optional: a hand-edited anki.json that leaves one out keeps the rest (the missing key takes its default).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AnkiConfig()
        endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? d.endpoint
        deck = try c.decodeIfPresent(String.self, forKey: .deck) ?? d.deck
        modelName = try c.decodeIfPresent(String.self, forKey: .modelName) ?? d.modelName
        frontField = try c.decodeIfPresent(String.self, forKey: .frontField) ?? d.frontField
        categoryField = try c.decodeIfPresent(String.self, forKey: .categoryField) ?? d.categoryField
        backField = try c.decodeIfPresent(String.self, forKey: .backField) ?? d.backField
        fillCategory = try c.decodeIfPresent(Bool.self, forKey: .fillCategory) ?? d.fillCategory
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? d.tags
        productionTag = try c.decodeIfPresent(String.self, forKey: .productionTag) ?? d.productionTag
    }

    public static var defaultPath: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("MacDict Community/anki.json").path
    }

    /// The saved config, or the defaults. Missing keys take their defaults; a file that isn't JSON at all
    /// also gives the defaults (`loadProblem` says so, so Settings can tell the owner).
    public static func load(path: String = defaultPath) -> AnkiConfig {
        if let data = FileManager.default.contents(atPath: path), let c = try? JSONDecoder().decode(AnkiConfig.self, from: data) { return c }
        return AnkiConfig()
    }

    /// Why `load` fell back to the defaults for an existing file (nil when it read fine or there is no file).
    public static func loadProblem(path: String = defaultPath) -> String? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        do { _ = try JSONDecoder().decode(AnkiConfig.self, from: data); return nil } catch {
            return "anki.json couldn't be read, so the defaults are in use (deck Default, note type Basic)."
        }
    }

    /// Writes the defaults on first launch so the owner has a file to edit (never overwrites one).
    public static func writeDefaultIfMissing(path: String = defaultPath) {
        guard !FileManager.default.fileExists(atPath: path) else { return }
        try? AnkiConfig().save(path: path)
    }

    public func save(path: String = defaultPath) throws {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try enc.encode(self).write(to: URL(fileURLWithPath: path))
    }
}

/// One `addNote` payload.
public struct AnkiNote: Sendable, Equatable {
    public var deck: String
    public var model: String
    public var fields: [String: String]
    public var tags: [String]

    /// AnkiConnect `note` parameter.
    public var json: [String: Any] {
        ["deckName": deck, "modelName": model, "fields": fields, "tags": tags,
         "options": ["allowDuplicate": false, "duplicateScope": "deck"]]
    }
}

public enum CardMapping {
    /// The extra facts shown on the back that come from the entry's structure (not its text):
    /// pronunciation and part of speech.
    public struct Header: Sendable, Equatable {
        public var pronunciation: String = ""
        public var partOfSpeech: String = ""
        public var senseNumber: Int?
        public init(pronunciation: String = "", partOfSpeech: String = "", senseNumber: Int? = nil) {
            self.pronunciation = pronunciation; self.partOfSpeech = partOfSpeech; self.senseNumber = senseNumber
        }
    }

    /// The header for a card. `openEntry` is the open entry's part of speech for the card's sense and its
    /// pronunciation, given only when the open entry is the card's own; otherwise the part of speech comes
    /// from the card's sense tag ("N2" → noun) and no pronunciation is borrowed from another entry.
    public static func header(for card: PageCard, openEntry: (partOfSpeech: String, pronunciation: String)?) -> Header {
        let sense = card.ref.parts?.sense
        guard let o = openEntry else { return Header(pronunciation: "", partOfSpeech: card.ref.partOfSpeechFromTag, senseNumber: sense) }
        return Header(pronunciation: o.pronunciation, partOfSpeech: o.partOfSpeech.isEmpty ? card.ref.partOfSpeechFromTag : o.partOfSpeech,
                      senseNumber: sense)
    }

    /// Notes for a card: recognition (front → meaning) and, when chosen, production (meaning/context → word).
    public static func notes(for card: PageCard, header: Header = Header(), config: AnkiConfig = AnkiConfig()) -> [AnkiNote] {
        var out: [AnkiNote] = []
        let deck = card.deck.isEmpty ? config.deck : card.deck
        let category = config.fillCategory ? categoryLine(header) : ""
        if card.recognition {
            var f = [config.frontField: html(card.front), config.backField: back(for: card, header: header)]
            if !config.categoryField.isEmpty { f[config.categoryField] = category }
            out.append(AnkiNote(deck: deck, model: config.modelName, fields: f, tags: config.tags + tagsFor(card)))
        }
        if card.production {
            var f = [config.frontField: productionFront(for: card, header: header), config.backField: productionBack(for: card, header: header)]
            if !config.categoryField.isEmpty { f[config.categoryField] = category }
            out.append(AnkiNote(deck: deck, model: config.modelName, fields: f, tags: config.tags + [config.productionTag] + tagsFor(card)))
        }
        return out
    }

    /// "ˈnōbilədē<br>Noun<br>2. own definition<br>- context<br><br>source"
    public static func back(for card: PageCard, header: Header) -> String {
        var lines: [String] = []
        if !header.pronunciation.isEmpty { lines.append(html(header.pronunciation)) }
        if !header.partOfSpeech.isEmpty { lines.append(html(header.partOfSpeech.prefix(1).uppercased() + header.partOfSpeech.dropFirst())) }
        let n = header.senseNumber ?? card.ref.parts?.sense
        lines.append((n.map { "\(SenseRef.printedNumber($0)). " } ?? "") + html(card.definition))
        if !card.context.isEmpty { lines.append("- " + html(card.context)) }
        var s = lines.joined(separator: "<br>")
        if !card.source.isEmpty { s += "<br><br>" + sourceHTML(card.source) }
        return s
    }

    /// Production front: the owner's definition, then the context with the word blanked out.
    /// Ends with a hidden card number so two cards with the same short definition ("(A1) very happy" for
    /// elated and ecstatic) are not refused by Anki as duplicates. It gives nothing away: it is not the word.
    public static func productionFront(for card: PageCard, header: Header) -> String {
        var s = "(\(html(card.ref.tag.isEmpty ? header.partOfSpeech : card.ref.tag))) " + html(card.definition)
        if !card.context.isEmpty { s += "<br>- " + html(blank(card.ref.headword, in: card.context)) }
        if card.id != 0 { s += "<span class=\"macdict-id\" style=\"display:none\"> #\(card.id)</span>" }
        return s
    }

    public static func productionBack(for card: PageCard, header: Header) -> String {
        var s = html(card.front)
        if !header.pronunciation.isEmpty { s += "<br>" + html(header.pronunciation) }
        if !card.context.isEmpty { s += "<br>- " + html(card.context) }
        if !card.source.isEmpty { s += "<br><br>" + sourceHTML(card.source) }
        return s
    }

    /// "the nobility of his bearing" → "the ____ of his bearing". Also catches simple inflections (faults, nobler),
    /// common English irregulars (ran, went, bought) and Korean conjugations (감사합니다, 했어요, 먹었다).
    public static func blank(_ word: String, in text: String) -> String {
        let w = word.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty else { return text }
        if TextNormalization.containsHangul(w) { return blankKorean(w, in: text) }
        guard w.count >= 2 else { return text }
        let stem = w.count > 4 && (w.hasSuffix("e") || w.hasSuffix("y")) ? String(w.dropLast()) : w
        var alternatives = [NSRegularExpression.escapedPattern(for: stem) + "[\\p{L}]*"]
        for form in irregularForms[w.lowercased()] ?? [] { alternatives.append(NSRegularExpression.escapedPattern(for: form)) }
        let pattern = "(?i)\\b(?:" + alternatives.joined(separator: "|") + ")\\b"
        return text.replacingOccurrences(of: pattern, with: "____", options: .regularExpression)
    }

    /// Whether `blank` hid the word anywhere (the editor warns when a production card would show it).
    public static func blanks(_ word: String, in text: String) -> Bool {
        text.isEmpty || blank(word, in: text) != text
    }

    /// 감사하다 → 감사[가-힣]* (감사합니다, 감사해요); 하다 → 하/해/했/합…; 먹다 → 먹[가-힣]* (먹었다);
    /// irregular stems whose last syllable changes (듣다 → 들었다, 돕다 → 도와) fall back to the first syllables.
    static func blankKorean(_ w: String, in text: String) -> String {
        var stem = w
        if stem.hasSuffix("다") { stem = String(stem.dropLast()) }
        var alternatives: [String] = []
        // A one-syllable stem must start a word (가다 must not blank the 가 inside 휴가).
        let start = stem.count <= 1 ? "(?<![가-힣])" : ""
        if stem == "하" {
            // Bare 하다: only its own forms, as whole words, so 하늘 and 해변 stay readable.
            let forms = ["하다", "한다", "했다", "해요", "했어요", "합니다", "했습니다", "하고", "해서", "하면", "하지", "하는", "하세요", "하십시오",
                         "하셨어요", "하자", "해라", "하니", "했고", "하며", "할까", "해도", "했는데", "하는데", "해", "했지", "할게요", "할래요", "함"]
            alternatives.append("(?<![가-힣])(?:" + forms.sorted { $0.count > $1.count }.joined(separator: "|") + ")(?![가-힣])")
        } else if stem.hasSuffix("하") {
            let base = String(stem.dropLast())
            alternatives.append(NSRegularExpression.escapedPattern(for: base) + "(?:하|해|했|합|한|할|함|히)[가-힣]*")
            if base.count >= 2 { alternatives.append(NSRegularExpression.escapedPattern(for: base)) }
        } else if !stem.isEmpty {
            alternatives.append(start + NSRegularExpression.escapedPattern(for: stem) + "[가-힣]*")
        }
        if stem == "하" {
            for a in alternatives {
                let out = text.replacingOccurrences(of: a, with: "____", options: .regularExpression)
                if out != text { return out }
            }
            return text
        }
        // Irregular stems change their last syllable's final consonant (듣 → 들었다, 돕 → 도와) or the one
        // before it (모르 → 몰라): match the same initial consonant and vowel there.
        if let last = stem.last, let cls = sameOnsetVowel(last) {
            alternatives.append(start + NSRegularExpression.escapedPattern(for: String(stem.dropLast())) + cls + "[가-힣]*")
        }
        if stem.count >= 2, let prev = stem.dropLast().last, let cls = sameOnsetVowel(prev) {
            alternatives.append(NSRegularExpression.escapedPattern(for: String(stem.dropLast(2))) + cls + "[가-힣]+")
        }
        for a in alternatives {
            let out = text.replacingOccurrences(of: a, with: "____", options: .regularExpression)
            if out != text { return out }
        }
        return text
    }

    /// "[드-듷]" for 듣: every syllable with the same initial consonant and vowel.
    static func sameOnsetVowel(_ c: Character) -> String? {
        guard let v = c.unicodeScalars.first?.value, c.unicodeScalars.count == 1, (0xAC00...0xD7A3).contains(v) else { return nil }
        let base = 0xAC00 + (v - 0xAC00) / 28 * 28
        guard let a = Unicode.Scalar(base), let b = Unicode.Scalar(base + 27) else { return nil }
        return "[\(Character(a))-\(Character(b))]"
    }

    /// Common English irregular forms (the blank must hide "ran" on a card for "run").
    static let irregularForms: [String: [String]] = {
        let rows = """
        be was were been being is am are|bear bore borne born|beat beaten|become became|begin began begun|bend bent|bind bound|bite bit bitten|\
        bleed bled|blow blew blown|break broke broken|breed bred|bring brought|build built|burn burnt|buy bought|catch caught|choose chose chosen|\
        come came|cost|creep crept|cut|deal dealt|dig dug|do did done does|draw drew drawn|dream dreamt|drink drank drunk|drive drove driven|\
        eat ate eaten|fall fell fallen|feed fed|feel felt|fight fought|find found|flee fled|fling flung|fly flew flown|forbid forbade forbidden|\
        forget forgot forgotten|forgive forgave forgiven|freeze froze frozen|get got gotten|give gave given|go went gone goes|grind ground|grow grew grown|\
        hang hung|have had has|hear heard|hide hid hidden|hold held|hurt|keep kept|kneel knelt|know knew known|lay laid|lead led|lean leant|\
        leap leapt|leave left|lend lent|lie lay lain|light lit|lose lost|make made|mean meant|meet met|pay paid|put|quit|read|ride rode ridden|\
        ring rang rung|rise rose risen|run ran|say said|see saw seen|seek sought|sell sold|send sent|set|shake shook shaken|shed|shine shone|\
        shoot shot|show shown|shrink shrank shrunk|shut|sing sang sung|sink sank sunk|sit sat|sleep slept|slide slid|sling slung|speak spoke spoken|\
        speed sped|spend spent|spin spun|spit spat|split|spread|spring sprang sprung|stand stood|steal stole stolen|stick stuck|sting stung|\
        stink stank stunk|stride strode|strike struck|strive strove striven|swear swore sworn|sweep swept|swim swam swum|swing swung|\
        take took taken|teach taught|tear tore torn|tell told|think thought|throw threw thrown|tread trod trodden|wake woke woken|wear wore worn|\
        weave wove woven|weep wept|win won|wind wound|withdraw withdrew withdrawn|wring wrung|write wrote written|mouse mice|goose geese|\
        foot feet|tooth teeth|man men|woman women|child children|person people|knife knives|leaf leaves|life lives|wife wives|half halves|good better best|bad worse worst
        """
        var t: [String: [String]] = [:]
        for row in rows.split(separator: "|") {
            let words = row.split(separator: " ").map(String.init)
            if let base = words.first { t[base] = Array(words.dropFirst()) }
        }
        return t
    }()

    static func categoryLine(_ h: Header) -> String {
        [h.partOfSpeech, h.senseNumber.map(SenseRef.printedNumber) ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func tagsFor(_ card: PageCard) -> [String] {
        (card.ref.tag.isEmpty ? [] : ["macdict::sense::\(card.ref.tag)"]) + (card.uid.isEmpty ? [] : [idTag(card.uid)])
    }

    /// The tag that proves a note is this card's own: `macdict::id::<uid>`, set on every note MacDict adds for the card.
    public static func idTag(_ uid: String) -> String { "macdict::id::\(uid)" }

    static func sourceHTML(_ source: String) -> String {
        if let u = URL(string: source), let scheme = u.scheme, scheme.hasPrefix("http") {
            return "<a href=\"\(html(source))\">\(html(u.host ?? source))</a>"
        }
        return html(source)
    }

    /// Escapes the owner's text for an Anki HTML field; newlines become <br>.
    public static func html<S: StringProtocol>(_ s: S) -> String {
        String(s).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\n", with: "<br>")
    }
}
