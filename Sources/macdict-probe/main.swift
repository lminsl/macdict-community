import DictionaryShim
import Foundation
import MacDictKit

// Developer probe for DictionaryServices and the lookup engine.
//   macdict-probe raw <dictionaryId> <method 0|1|2> <max> <term> [full]
//   macdict-probe lookup <term> [--exact] [--ke]
//   macdict-probe dicts
//   macdict-probe forms <path-to-tsv>
//   macdict-probe rewrite-prompt <word>      (the rewrite prompt with the configured rules, no dictionary text)
//   macdict-probe refined-display [word…]   (JSON of what the Refined screens show; no words = every refined file)
//   macdict-probe coverage-check [--json] [word…]  (RewriteCoverage over the refined folder: failing words and their problems)

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else {
    print("usage: macdict-probe raw|lookup|dicts …"); exit(2)
}

switch command {
case "rewrite-prompt":
    guard args.count > 1, let rules = RewriteRules.load() else { print("usage: macdict-probe rewrite-prompt <word> (check the custom rules directory)"); exit(2) }
    print(RewritePrompts.rewrite(word: args[1], rules: rules, sources: RewriteSources(ke: [], noad: [])))

case "refined-display":
    let lib = RefinedLibrary(folder: RefinedLibrary.defaultFolder)
    let words = args.count > 1 ? Array(args.dropFirst()) : lib.words
    var out: [String: Any] = [:]
    for w in words {
        guard let e = lib.entry(for: w) else { continue }
        var sections: [[String: Any]] = []
        for sec in e.sections {
            let senses: [[String: Any]] = sec.senses.map { s in
                ["n": s.n, "pattern": LearningText.pattern(s.pattern, headword: e.word), "register": LearningText.register(s.register),
                 "gloss": s.gloss, "note": LearningText.note(s.note), "watch": LearningText.watchOut(s.note),
                 "closest": s.isPhraseGloss ? LearningText.trimMeta(s.closestWord) : "", "meant": s.isPhraseGloss ? LearningText.trimMeta(s.meantMeaning) : "",
                 "examples": s.examples.compactMap(LearningText.example).map { ["en": $0.en, "ko": $0.ko] }]
            }
            let more: [[String: String]] = sec.more.compactMap { LearningText.moreLine($0, headword: e.word) }.map { ["label": $0.label, "gloss": $0.gloss, "register": $0.register] }
            let dropped = sec.more.filter { LearningText.moreLine($0, headword: e.word) == nil }.map { $0.label + " :: " + $0.gloss }
            sections.append(["pos": sec.pos, "senses": senses, "more": more, "more_raw_count": sec.more.count, "more_dropped": dropped])
        }
        out[w] = ["top_note": LearningText.trimMeta(e.topNote), "sections": sections]
    }
    let data = try! JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])
    print(String(data: data, encoding: .utf8)!)

case "coverage-check":
    // Reads each refined file and its KE/NOAD text (in memory only) and lists the words that fail the coverage check.
    let json = args.contains("--json")
    let lib = RefinedLibrary(folder: RefinedLibrary.defaultFolder)
    let named = args.dropFirst().filter { !$0.hasPrefix("--") }
    let words = named.isEmpty ? lib.words : Array(named)
    var out: [String: Any] = [:]
    var failing = 0, cosmeticOnly = 0
    for w in words {
        guard let url = lib.fileURL(for: w), let data = try? Data(contentsOf: url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
        let src = RewriteSources.fromSystemDictionaries((obj["word"] as? String) ?? w)
        let problems = RewriteCoverage.problems(obj, word: w, sources: src)
        let contentProblems = problems.filter { !RewriteCoverage.isCosmetic($0) }
        let u = RewriteCoverage.unaccounted(obj, word: w, sources: src)
        let round = (obj["round"] as? String) ?? (obj["spec_version"] as? String) ?? "?"
        if !contentProblems.isEmpty { failing += 1 } else if !problems.isEmpty { cosmeticOnly += 1 }
        out[w] = ["round": round, "spec": obj["spec_version"] as? String ?? "", "problems": problems, "content_problems": contentProblems,
                  "ke_senses": u.total, "unaccounted": u.missing.map(\.description)]
        if !json, !contentProblems.isEmpty {
            print("\(w) [\(round)] \(contentProblems.count) problem(s) (+\(problems.count - contentProblems.count) display-only)")
            for p in contentProblems.prefix(6) { print("   - \(p)") }
        }
    }
    if json {
        let data = try! JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        print(String(data: data, encoding: .utf8)!)
    } else {
        print("\(failing) of \(out.count) refined files fail the coverage check (content); \(cosmeticOnly) more fail only on fields the display already cleans")
    }

case "dicts":
    let found = SystemDictionaryBackend().availableDictionaries()
    for d in DictionaryID.allCases { print(found.contains(d) ? "✓" : "✗", d.rawValue, d.displayName) }

case "raw":
    guard args.count >= 5, let method = UInt(args[2]), let maxR = Int(args[3]) else {
        print("usage: macdict-probe raw <dictionaryId> <method 0|1|2> <max> <term> [full]"); exit(2)
    }
    let id = args[1], term = args[4]
    let full = args.count > 5
    let arr = (MDCopyRecords(id as CFString, term as CFString, method, maxR, full ? 3 : 2) as NSArray?) ?? []
    print("count=\(arr.count)")
    for r in arr {
        let r = r as! NSDictionary
        let plain = (r["plainText"] as? String ?? "").prefix(full ? 4000 : 140).replacingOccurrences(of: "\n", with: " ⏎ ")
        print("- hw=[\(r["headword"] ?? "")] raw=[\(r["rawHeadword"] ?? "")] title=[\(r["title"] ?? "")] rs=[\(r["recordString"] ?? "")]")
        print("   plain: \(plain)")
        if full { print("   html: \(r["html"] as? String ?? "")") }
    }

case "lookup":
    guard args.count >= 2 else { print("usage: macdict-probe lookup <term> [--exact] [--ke]"); exit(2) }
    let term = args[1]
    let exact = args.contains("--exact")
    let dicts: [DictionaryID]? = args.contains("--ke") ? [.koreanEnglish] : nil
    let engine = LookupEngine(backend: SystemDictionaryBackend(), speller: SystemSpellingGuesser())
    let start = Date()
    let o = engine.lookup(LookupRequest(query: term, exactOnly: exact, dictionaries: dicts))
    print("query=\(o.query) routing=\(o.routing) searched=\(o.searched.map(\.displayName)) (\(Int(Date().timeIntervalSince(start) * 1000)) ms)")
    if let r = o.resolution { print("resolution: \(r.bannerText) exactButton=\(r.offersExactSearch)") }
    for g in o.groups {
        print("[\(g.dictionary.displayName)] \(g.items.count) rows, \(g.visibleItems.count) visible")
        let visibleIDs = Set(g.visibleItems.map(\.id))
        for it in g.items {
            print("  \(visibleIDs.contains(it.id) ? "*" : " ")\(it.headwordWithSuperscript) \(it.partOfSpeech ?? "-") hanja=\(it.hanja ?? "-") pos#=\(it.posElementIndex.map(String.init) ?? "-") gloss=\(it.gloss)")
            if let b = o.banner(for: it) { print("      banner: \(b.bannerText)") }
        }
        if let first = g.items.first { let h = o.homonyms(of: first); if !h.isEmpty { print("   homonyms: \(h.map { $0.headwordWithSuperscript + " · " + $0.gloss })") } }
    }
    if let d = o.defaultItem() { print("opens: \(d.headwordWithSuperscript) \(d.hanja ?? "") · \(d.gloss)") }
    if !o.alsoFormOf.isEmpty { print("also a form of: \(o.alsoFormOf)") }
    if !o.relatedEntries.isEmpty { print("see also: \(o.relatedEntries)") }
    if !o.startsWith.isEmpty { print("starts with (\(o.startsWith.count)): \(o.startsWith.prefix(12))") }
    if o.isEmpty { print("NO ENTRY. suggestions=\(o.suggestions) stem=\(o.startsWithStem ?? "-")") }

case "forms":
    // macdict-probe forms [path/to/korean-forms.tsv]
    guard args.count > 1 else { print("usage: macdict-probe forms <path-to-tsv>"); exit(2) }
    let path = args[1]
    guard let tsv = try? String(contentsOfFile: path, encoding: .utf8) else { print("cannot read \(path)"); exit(2) }
    let engine = LookupEngine(backend: SystemDictionaryBackend())
    var failures = 0
    for row in KoreanFormAcceptance.parse(tsv) {
        let o = engine.lookup(LookupRequest(query: row.input))
        if let f = KoreanFormAcceptance.failure(row, outcome: o) { failures += 1; print("✗ \(f)") }
        else { print("✓ \(row.input) → \(KoreanFormAcceptance.openedForm(o) ?? "-")") }
    }
    print("\(failures) failing")
    exit(failures == 0 ? 0 : 1)

case "related":
    // macdict-probe related <headword>: dictionary-derived Related words (no AI).
    guard args.count >= 2 else { print("usage: macdict-probe related <headword>"); exit(2) }
    let engine = LookupEngine(backend: SystemDictionaryBackend())
    let r = engine.relatedWords(for: args[1], records: engine.records(forHeadword: args[1]))
    for g in RelatedWords.Group.allCases {
        print("\(g.title): " + r.items(g).map { "\($0.word) (\($0.why))" }.joined(separator: ", "))
    }

case "phrases":
    // macdict-probe phrases <headword> [english|ke]: the phrase elements PhraseFinder reads from the entry.
    guard args.count >= 2 else { print("usage: macdict-probe phrases <headword> [english|ke]"); exit(2) }
    let dict: DictionaryID = args.count > 2 && args[2] == "ke" ? .koreanEnglish : .english
    let recs = (MDCopyRecords(dict.rawValue as CFString, args[1] as CFString, 0, 5, 3) as NSArray?) ?? []
    for r in recs {
        let html = (r as! NSDictionary)["html"] as? String ?? ""
        for (i, e) in PhraseFinder.elements(html: html).enumerated() { print("\(i)\t\(e.block)\t\(e.lemma)\(e.isCrossReference ? "\t☞" : "")") }
        if args.count > 3, let s = PhraseFinder.find(args[3], html: html) { print("find → #\(s.index) \(s.lemma) siblings=\(s.siblings)\(s.isCrossReference ? " crossRef" : "")\(s.isPartial ? " partial" : "")") }
        break
    }

default:
    print("unknown command"); exit(2)
}
