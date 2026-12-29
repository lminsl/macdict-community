import CryptoKit
import Foundation

// Optional English → Korean editing. No source entries or private rule bundle ship with this app.
// The selected provider receives the source excerpts when the learner requests a rewrite.

public struct RewriteRules: Sendable, Equatable {
    public static let specFile = "SPEC.md"
    public static let whyFile = "WHY-DICTIONARIES-FAIL.md"
    public static let examplesFile = "NOAD-EXAMPLES.md"
    public static let fileNames = [specFile, whyFile, examplesFile]
    /// One file never goes past this (a runaway file would only bloat every prompt).
    static let maxFileCharacters = 60_000

    public var spec: String
    public var why: String
    public var examples: String

    public init(spec: String, why: String, examples: String) {
        self.spec = spec; self.why = why; self.examples = examples
    }

    /// First 12 hex digits of the SHA-256 of the three files: changes whenever a rule does.
    public var hash: String {
        var h = SHA256()
        for part in [spec, why, examples] { h.update(data: Data(part.utf8)); h.update(data: Data([0])) }
        return h.finalize().prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// "rules-3fa9c01b22de": recorded in each auto entry's provenance.
    public var version: String { "rules-\(hash)" }

    /// Original editorial guidance for a fresh installation. The compact prompts implement these rules.
    public static let builtIn = RewriteRules(
        spec: "Group related uses by meaning. Give each use one clear Korean equivalent and an English usage pattern. Account for phrases and phrasal verbs.",
        why: "Use New Ace as the starting point and Oxford to check meaning, register and grammar. Preserve important differences. Avoid synonym lists.",
        examples: "Check every bilingual example for natural grammar and faithful meaning. Prefer distinct complete sentences. Credit source material and identify edits."
    )

    /// An explicit override must be complete. Never silently ignore incomplete custom rules.
    public static func load() -> RewriteRules? {
        guard let path = ProcessInfo.processInfo.environment["MACDICT_COMMUNITY_RULES_DIR"], !path.isEmpty else {
            return builtIn
        }
        return load(from: URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true))
    }

    public static func load(from folder: URL?) -> RewriteRules? {
        guard let folder else { return nil }
        func read(_ name: String) -> String? {
            guard let s = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) else { return nil }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : String(t.prefix(maxFileCharacters))
        }
        guard let a = read(specFile), let b = read(whyFile), let c = read(examplesFile) else { return nil }
        return RewriteRules(spec: a, why: b, examples: c)
    }
}

/// The owner's Korean–English and NOAD entry text for one word, passed to the provider and then forgotten.
public struct RewriteSources: Sendable, Equatable {
    public var ke: [String]
    public var noad: [String]
    public init(ke: [String], noad: [String]) { self.ke = ke; self.noad = noad }
    public var isEmpty: Bool { ke.allSatisfy { $0.isEmpty } && noad.allSatisfy { $0.isEmpty } }
    /// One entry never goes past this many characters in a prompt.
    static let maxEntryCharacters = 30_000
}

// MARK: Prompts

public enum RewritePrompts {
    public static let system = """
    You are the rewriting pipeline for a Korean learner's dictionary of English words. You follow the supplied spec, golden rules and \
    example principles exactly. You answer with one JSON object and nothing else: no prose, no code fence.
    """

    static func rulesBlock(_ r: RewriteRules) -> String {
        """
        ===== SPEC.md =====
        \(r.spec)

        ===== WHY-DICTIONARIES-FAIL.md (golden rules and failure types) =====
        \(r.why)

        ===== NOAD-EXAMPLES.md (how examples are chosen) =====
        \(r.examples)
        """
    }

    static func sourcesBlock(_ s: RewriteSources) -> String {
        func block(_ title: String, _ texts: [String]) -> String {
            let real = texts.filter { !$0.isEmpty }
            guard !real.isEmpty else { return "===== \(title) =====\n(no entry in this dictionary)" }
            return real.enumerated().map { i, t in
                "===== \(title)\(real.count > 1 ? " (entry \(i + 1) of \(real.count))" : "") =====\n\(String(t.prefix(RewriteSources.maxEntryCharacters)))"
            }.joined(separator: "\n\n")
        }
        return block("NOAD (New Oxford American Dictionary) entry text", s.noad) + "\n\n" + block("KE (Korean–English dictionary) entry text", s.ke)
    }

    static let automaticNotes = """
    Automatic run, notes for this run:
    - You have only the NOAD and KE text pasted below; there is no Merriam-Webster and no other file.
    - KE example lines often fuse the English and the Korean without "=>": split them carefully before quoting or reusing KE's Korean.
    - Prefer KE's own Korean translation for an example unless it is wrong or unnatural; always list KE's translation in ko_alternatives when KE has this example.
    - Search for a truly 1-to-1 Korean word first; use the frame rule only as a fallback and record every word you tried in gloss_check as "tried": [{"ko", "rejected_because"}].
    - Output ONE JSON object in the refined spec format ("spec_version": "round2-v2"): word, spec_version, sources, entries[] (homograph, pos, senses[], more_senses, dropped, noad_flaws), optional top_note_ko. \
    Each sense: n, pattern, register, cite, ke_map, gloss_ko, one_to_one, gloss_check, closest_word + meant_meaning when one_to_one is false, note_ko, examples[] (en, ko, en_source, ko_source, why, ko_alternatives), changed.
    - Do not write "round", "version" or "provenance": the app adds them.
    - Every example is a complete sentence. At most about 8 main senses; the rest as one-liners in more_senses.

    What the learner reads (pattern, register, gloss_ko, note_ko, top_note_ko, closest_word, meant_meaning, the examples' en and ko, \
    more_senses). These rules override anything above:
    - pattern: only a short usage frame written with the headword, the way a learner would copy it: "attend + 장소", "attend to + 일", \
    "be set in + 장소". Never grammar codes or labels (V, N, obj, ADJ, [no object], [with object], countable, attributive, 가산, 불가산), \
    never an explanation, never a source. When the sense has no frame worth copying, write just the headword. NOAD's labels still guide \
    the sense and the Korean valency; they do not go into pattern.
    - note_ko (and top_note_ko): optional, one short Korean sentence about meaning or usage (a nuance, a confusable word, a ✗ mistake). \
    Not a grammar lecture: no talk of 목적어, 타동사/자동사, 가산/불가산, 수동태 or parts of speech.
    - register: one short label (formal, informal, literary, archaic, dated, figurative, derogatory, humorous, technical, US, British, \
    or a field such as law or medicine), or "" when neutral. Never a sentence.
    - more_senses: every item is {"label": the English phrase or a short English label, "gloss_ko": its Korean}. No sense numbers, \
    no NOAD/KE tags.
    - Never mention the source dictionaries (NOAD, KE, Merriam-Webster), their labels or markup, or sense numbers ("sense 3", "NOAD 1a", "vt 2"), \
    and never write pipeline text: no "internal", rule or taxonomy ids (R2-rule3, T17, P6, G1), field names (more_senses, closest_word), \
    file paths, verification status, "Exempt", or remarks about this run, its scope or the user's request. Sources and reasons go only in \
    cite, ke_map, en_source, ko_source, why and changed.

    Counter-rules (mistakes found in earlier rewrites):
    - Use the ordinary Korean word a learner would use: dismiss → 해고하다, charge → 기소되다, heron → 왜가리. Write a descriptive phrase only when no such word exists.
    - Never copy the gloss phrase into an example's Korean; translate the sentence as a Korean writer would.
    - Keep KE's Korean translation of an example unless it is wrong.
    - Keep imperatives and questions as imperatives and questions.
    - Don't drop a common use just because the NOAD text lacks it: put it in more_senses.
    - A much more common sense may come first, even when NOAD lists it later.
    """

    /// `notes` / `rulesText` replace the automatic-run notes and the pasted rules (the bench tries prompt variants this way;
    /// the app always uses the defaults).
    public static func rewrite(word: String, rules: RewriteRules, sources: RewriteSources, problems: [String] = [],
                               notes: String? = nil, rulesText: String? = nil) -> String {
        var s = (rulesText ?? rulesBlock(rules)) + "\n\n" + (notes ?? automaticNotes) + "\n\nWord to rewrite: \(word)\n\n" + sourcesBlock(sources)
        if !problems.isEmpty {
            s += "\n\nYour previous answer was rejected by the validator. Fix every problem and answer again with the complete JSON object:\n"
                + problems.prefix(25).map { "- \($0)" }.joined(separator: "\n")
        }
        return s + "\n\nAnswer with the JSON object only."
    }

    /// The one targeted retry: only the validator's remaining complaints and the previous JSON (no rules, no sources).
    /// With `sources` (when a problem needs the dictionary text, e.g. KE senses to account for), the NOAD and KE text is added.
    public static func fix(word: String, previous: String, problems: [String], sources: RewriteSources? = nil) -> String {
        var s = """
        Fix the listed problems in this JSON rewrite of "\(word)". Change nothing else: keep every other field exactly as it is, and keep the same format.

        Problems:
        \(problems.prefix(25).map { "- \($0)" }.joined(separator: "\n"))

        ===== PREVIOUS JSON =====
        \(previous)
        """
        if let sources { s += "\n\n" + sourcesBlock(sources) }
        return s + "\n\nAnswer with the complete corrected JSON object only."
    }

}

// MARK: Reading the AI's JSON, and the strict check against the spec

public enum RewriteJSON {
    /// The first top-level JSON object in `text` (a code fence or a sentence around it is tolerated).
    public static func object(in text: String) -> [String: Any]? {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(text[a...b].utf8))) as? [String: Any]
    }

}

/// The strict check against the refined spec (round2-v2): shape, required fields, 1-to-1 consistency, provenance on every example.
public enum RefinedSpecValidator {
    public static func validate(_ obj: [String: Any], word: String) -> [String] {
        var errors: [String] = []
        func e(_ s: String) { errors.append(s) }
        func str(_ v: Any?) -> String { (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

        if TextNormalization.rewriteKey(str(obj["word"])) != TextNormalization.rewriteKey(word) { e("\"word\" must be \"\(word)\"") }
        if str(obj["spec_version"]).isEmpty { e("\"spec_version\" is missing (use \"round2-v2\")") }
        if !(obj["sources"] is [String: Any]) { e("\"sources\" must be an object like {\"noad\": true, \"ke\": true, \"mw\": false}") }
        guard let entries = obj["entries"] as? [[String: Any]], !entries.isEmpty else { e("\"entries\" must be a non-empty list"); return errors }
        for key in ["noad_flaws"] where obj[key] != nil && !(obj[key] is [Any]) { e("\"\(key)\" must be a list") }

        for (ei, entry) in entries.enumerated() {
            let ep = "entries[\(ei)]"
            if !(entry["homograph"] is Int) { e("\(ep).homograph must be an integer") }
            if str(entry["pos"]).isEmpty { e("\(ep).pos is missing") }
            for key in ["more_senses", "dropped"] where entry[key] != nil && !(entry[key] is [Any]) { e("\(ep).\(key) must be a list") }
            // A section with no numbered senses (only phrases or one-liners in more_senses) is allowed; the whole file needs at least one sense.
            guard let senses = entry["senses"] as? [[String: Any]] else { e("\(ep).senses must be a list"); continue }
            if senses.isEmpty, (entry["more_senses"] as? [Any])?.isEmpty ?? true { e("\(ep) has neither senses nor more_senses") }
            var seen = Set<Int>()
            var rootNumber: Int?
            for (si, s) in senses.enumerated() {
                let p = "\(ep).senses[\(si)]"
                guard let n = s["n"] as? Int else { e("\(p).n must be an integer"); continue }
                if !seen.insert(n).inserted { e("\(p).n = \(n) is used twice") }
                if let parent = s["parent_n"] {
                    if let number = parent as? Int, number > 0, number == rootNumber, number < n {
                        // Valid one-level branch of the current root in this section.
                    } else { e("\(p).parent_n must reference the current preceding main sense") }
                } else { rootNumber = n }
                if str(s["pattern"]).isEmpty { e("\(p).pattern is missing") }
                if str(s["gloss_ko"]).isEmpty { e("\(p).gloss_ko is missing") }
                // register is optional in practice (a real run left it out); the reader treats a missing one as neutral.
                if s["register"] != nil, !(s["register"] is String) { e("\(p).register must be a string") }
                if s["cite"] != nil, !(s["cite"] is [Any]) { e("\(p).cite must be a list") }
                if !((s["ke_map"] as? [Any])?.allSatisfy { $0 is String } ?? false) { e("\(p).ke_map must be a list of strings (use [] when no KE sense maps)") }
                // The New Ace editor selects a contextual gloss and makes no claim of
                // lexical equivalence. Only the older round-2 format requires that audit.
                let editorial = str(obj["spec_version"]) == "new-ace-v1"
                let one = s["one_to_one"] as? Bool
                if !editorial && one == nil { e("\(p).one_to_one must be true or false") }
                let checks = s["gloss_check"] as? [[String: Any]]
                if checks == nil { e("\(p).gloss_check must be a list") }
                for (ci, c) in (checks ?? []).enumerated() {
                    if str(c["ko"]).isEmpty { e("\(p).gloss_check[\(ci)].ko is missing") }
                    let verdict = str(c["verdict"]).lowercased()
                    if verdict.isEmpty { e("\(p).gloss_check[\(ci)].verdict is missing") }
                    if one == true && verdict == "ambiguous" { e("\(p): gloss_check[\(ci)] is ambiguous but one_to_one is true") }
                }
                if one == true, (checks ?? []).isEmpty { e("\(p): one_to_one is true but gloss_check is empty") }
                if one == false {
                    if str(s["closest_word"]).isEmpty { e("\(p): one_to_one is false, so closest_word is required") }
                    if str(s["meant_meaning"]).isEmpty { e("\(p): one_to_one is false, so meant_meaning is required") }
                }
                guard let examples = s["examples"] as? [[String: Any]], !examples.isEmpty else { e("\(p).examples must be a non-empty list"); continue }
                for (xi, x) in examples.enumerated() {
                    let xp = "\(p).examples[\(xi)]"
                    for key in ["en", "ko", "en_source", "ko_source", "why"] where str(x[key]).isEmpty { e("\(xp).\(key) is missing") }
                    if let alts = x["ko_alternatives"] {
                        guard let list = alts as? [[String: Any]] else { e("\(xp).ko_alternatives must be a list of objects"); continue }
                        for (ai, a) in list.enumerated() where str(a["ko"]).isEmpty { e("\(xp).ko_alternatives[\(ai)].ko is missing") }
                    } else { e("\(xp).ko_alternatives must be a list (use [] when none)") }
                }
            }
        }
        if !entries.contains(where: { !(($0["senses"] as? [Any]) ?? []).isEmpty }) { e("no entry has any sense") }
        if errors.isEmpty, RefinedEntry.parse((try? JSONSerialization.data(withJSONObject: obj)) ?? Data()) == nil { e("the file does not parse as a refined entry") }
        return errors
    }
}

// MARK: The pipeline: rewrite → repair format slips → validate (→ one targeted retry)

public enum RewriteStage: String, Sendable, Equatable {
    case writing
    public var label: String { "writing the entry" }
}

/// What the pipeline produced, before it is written to disk.
public struct RewriteDraft: @unchecked Sendable {
    public var object: [String: Any]
    public var provider: AIProviderID
    public var seconds: TimeInterval
    /// Format slips repaired by `RewriteNormalizer` (recorded in provenance as "repairs"), and the total calls across batches, including corrections.
    public var repairs: [String]
    public var calls: Int
    /// The coverage check's problem counts on the first answer and after the retry ({"first", "left"}), when it ran.
    public var coverage: [String: Int]?
    /// In batch order, including any malformed responses corrected by a second call.
    /// The single provider field remains the lead writer for old readers.
    public var fastModels: [String]? = nil
    public var fastProviders: [String]? = nil
    public init(object: [String: Any], provider: AIProviderID, seconds: TimeInterval, repairs: [String] = [], calls: Int = 1,
                coverage: [String: Int]? = nil) {
        self.object = object; self.provider = provider; self.seconds = seconds; self.repairs = repairs; self.calls = calls; self.coverage = coverage
    }
}

public enum RewriteFailure: Error, Equatable {
    /// Every provider is resting, offline or didn't answer. `retryAt` is the earliest end of a cooldown, if every provider rests.
    case providersUnavailable(String, retryAt: Date?)
    /// The answer was not valid against the spec, twice.
    case invalid([String])
    case noRules
    case noSources
}

public struct AutoRewriter: Sendable {
    public var chain: AIProviderChain
    public var rules: RewriteRules
    /// One call's limit. A rewrite writes a whole entry; the reference box's 45 s would be far too short.
    public var timeout: TimeInterval = 180
    public var maxTokens = 24_000
    /// The coverage check (RewriteCoverage) after the validator; its problems go to the same single targeted retry.
    public var coverageCheck = true
    /// Prompt overrides for the bench (nil = the app's own notes and pasted rules).
    public var notes: String?
    public var rulesText: String?

    public init(chain: AIProviderChain, rules: RewriteRules, timeout: TimeInterval = 180) {
        self.chain = chain; self.rules = rules; self.timeout = timeout
    }

    private func ask(_ system: String, _ user: String, purpose: String, beforeCall: @Sendable () async -> Void) async throws -> AIAnswer {
        await beforeCall()
        try Task.checkCancellation()
        do {
            return try await chain.send(AIRequest(system: system, user: user, maxTokens: maxTokens, timeout: timeout,
                                                isRefine: true), purpose: purpose)
        } catch let err as AIError {
            throw RewriteFailure.providersUnavailable(err.description, retryAt: restingUntil())
        }
    }

    /// Draft JSON from an answer: the format slips are repaired first, then the strict validator runs.
    private func check(_ text: String, word: String) -> (obj: [String: Any]?, problems: [String], repairs: [String]) {
        guard let raw = RewriteJSON.object(in: text) else { return (nil, ["the answer was not a JSON object"], []) }
        let n = RewriteNormalizer.normalize(raw)
        return (n.object, RefinedSpecValidator.validate(n.object, word: word), n.repairs)
    }

    /// Give the AI reference box priority before starting the parallel writers.
    /// A malformed batch gets one isolated retry. Unsupported source layouts and
    /// custom rules retain the original full-entry prompt and validation retry.
    public func run(word: String, sources: RewriteSources,
                    stage: @Sendable (RewriteStage) -> Void = { _ in },
                    beforeCall: @Sendable () async -> Void = {}) async throws -> RewriteDraft {
        let started = Date()
        stage(.writing)
        if notes == nil, rulesText == nil, rules == .builtIn {
            let fast = FastRewrite(word: word, sources: sources)
            if fast.supported {
                let batches = fast.batches()
                await beforeCall()
                let runs = try await withThrowingTaskGroup(of: (Int, [AIAnswer]).self) { group in
                    for (i, batch) in batches.enumerated() {
                        group.addTask {
                            let answer = batch.assigned(try await ask(FastRewrite.system, batch.prompt, purpose: "rewrite", beforeCall: {}))
                            guard let issue = batch.issue(answer.text) else { return (i, [answer]) }
                            let fix = batch.prompt + "\nRedo your assigned lines only. Correct this error: " + issue
                            let retry = batch.assigned(try await ask(FastRewrite.system, fix, purpose: "rewrite-fix", beforeCall: {}))
                            if let remaining = batch.issue(retry.text) { throw RewriteFailure.invalid([remaining]) }
                            return (i, [answer, retry])
                        }
                    }
                    var results = [(Int, [AIAnswer])]()
                    for try await result in group { results.append(result) }
                    return results.sorted { $0.0 < $1.0 }.map { $0.1 }
                }
                let answers = runs.compactMap { $0.last }
                let attempts = runs.flatMap { $0 }
                guard let first = answers.first, let raw = fast.assemble(answers.map { $0.text }.joined(separator: "\n")) else {
                    throw RewriteFailure.invalid(["incomplete compact entry"])
                }
                let n = RewriteNormalizer.normalize(raw)
                let problems = RefinedSpecValidator.validate(n.object, word: word) + coverageProblems(n.object, word: word, sources: sources)
                guard problems.isEmpty else { throw RewriteFailure.invalid(problems) }
                var result = RewriteDraft(object: n.object, provider: first.provider, seconds: Date().timeIntervalSince(started),
                                          repairs: n.repairs, calls: attempts.count, coverage: coverageCheck ? ["first": 0, "left": 0] : nil)
                result.fastProviders = attempts.map { $0.provider.rawValue }
                result.fastModels = attempts.map {
                    switch $0.provider {
                    case .codex: CodexCLIProvider.refineModel
                    case .claude: "CLI default"
                    case .anthropicAPI: AIReference.model
                    }
                }
                return result
            }
        }
        var calls = 1
        var answer = try await ask(RewritePrompts.system, RewritePrompts.rewrite(word: word, rules: rules, sources: sources, notes: notes, rulesText: rulesText),
                                   purpose: "rewrite", beforeCall: beforeCall)
        var (draft, problems, repairs) = check(answer.text, word: word)
        var coverage = draft.map { coverageProblems($0, word: word, sources: sources) } ?? []
        let coverageFirst = coverage.count
        if draft == nil || !problems.isEmpty || !coverage.isEmpty {
            calls += 1
            let prompt: String
            let purpose: String
            if let draft {
                // KE senses to account for need the dictionary text; every other problem is fixed from the JSON alone.
                let needsSources = coverage.contains { $0.hasPrefix("KE senses not accounted for") }
                prompt = RewritePrompts.fix(word: word, previous: Self.compact(draft), problems: problems + coverage,
                                            sources: needsSources ? sources : nil)
                purpose = "rewrite-fix"
            } else {
                // No JSON to correct: ask for the entry again, naming the problem.
                prompt = RewritePrompts.rewrite(word: word, rules: rules, sources: sources, problems: problems, notes: notes, rulesText: rulesText)
                purpose = "rewrite-retry"
            }
            let previous = (draft, repairs)
            answer = try await ask(RewritePrompts.system, prompt, purpose: purpose, beforeCall: beforeCall)
            let second = check(answer.text, word: word)
            if second.obj == nil || !second.problems.isEmpty, problems.isEmpty, let kept = previous.0 {
                // The retry was only for coverage and broke the entry: keep the valid first answer.
                draft = kept
            } else {
                (draft, problems) = (second.obj, second.problems)
                repairs += second.repairs
            }
            coverage = draft.map { coverageProblems($0, word: word, sources: sources) } ?? []
        }
        guard let current = draft, problems.isEmpty else { throw RewriteFailure.invalid(problems) }
        // Coverage problems left after the one retry do not block the entry; they are counted in its provenance.
        return RewriteDraft(object: current, provider: answer.provider, seconds: Date().timeIntervalSince(started), repairs: repairs, calls: calls,
                            coverage: coverageCheck ? ["first": coverageFirst, "left": coverage.count] : nil)
    }

    func coverageProblems(_ obj: [String: Any], word: String, sources: RewriteSources) -> [String] {
        // Content problems only: what the Refined screen already cleans up (pattern codes, register notes, tags) does not cost a retry.
        coverageCheck ? RewriteCoverage.problems(obj, word: word, sources: sources, content: true) : []
    }

    static func compact(_ obj: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    /// When every provider that is installed rests until a known time, the earliest such time.
    func restingUntil() -> Date? {
        let usable = chain.providers.filter { $0.isAvailable }
        guard !usable.isEmpty else { return nil }
        let untils = usable.compactMap { chain.cooldowns.until($0.id, now: chain.now()) }
        return untils.count == usable.count ? untils.min() : nil
    }
}

// MARK: Writing refined/<word>.json

/// How an auto entry marks itself in the file: `"round": "auto"`, `"version"`, and a provenance block.
public enum AutoEntryFile {
    public static let round = "auto"

    /// What is in `refined/<word>.json`.
    public enum State: Equatable, Sendable {
        /// One of MacDict's own entries, with its version.
        case auto(version: Int)
        /// A pilot file that reads as a refined entry: never touched.
        case pilot
        /// A file that claims to be a pilot file (its spec_version or round says so) but does not read: never overwritten.
        case brokenPilot
        /// Zero bytes, or text that is not a refined entry and claims nothing: it blocks nothing; it is moved aside before a rewrite.
        case junk
    }

    /// Nil when there is no file.
    public static func state(at url: URL) -> State? {
        guard let data = try? Data(contentsOf: url) else {
            return FileManager.default.fileExists(atPath: url.path) ? .junk : nil
        }
        return classify(data)
    }

    public static func classify(_ data: Data) -> State {
        let text = String(decoding: data, as: UTF8.self)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .junk }
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if obj["round"] as? String == round {
                return .auto(version: obj["version"] as? Int ?? 1)
            }
            if let e = RefinedEntry.parse(data), e.sections.contains(where: { !$0.senses.isEmpty }) { return .pilot }
            let spec = (obj["spec_version"] as? String ?? "").lowercased()
            let claims = spec.hasPrefix("pilot") || spec.hasPrefix("round") || (obj["round"] != nil)
            return claims ? .brokenPilot : .junk
        }
        // Not JSON at all (a cut-off copy, an editor's leftovers): it is MacDict's own only if it says so; a pilot claim is respected.
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if has(#""round"\s*:\s*"auto""#) { return .junk }
        if has(#""spec_version"\s*:\s*"(pilot|round)"#) || has(#""round"\s*:\s*["0-9]"#) { return .brokenPilot }
        return .junk
    }

    public enum WriteResult: Equatable, Sendable {
        case written(version: Int)
        /// A pilot (or any non-auto) file is there: never overwritten.
        case pilotFileExists
        /// A file is there and `replace` was not asked for.
        case alreadyThere
    }

    /// `<refined>/../auto-history`, where replaced and moved-aside files are kept (nothing is ever deleted).
    static func historyFolder(for folder: URL) -> URL {
        folder.deletingLastPathComponent().appendingPathComponent("auto-history", isDirectory: true)
    }

    /// Moves a file that blocks nothing (zero bytes, junk) out of the refined folder, into auto-history.
    static func moveAside(_ url: URL, in folder: URL, now: Date) throws {
        let fm = FileManager.default
        let history = historyFolder(for: folder)
        try fm.createDirectory(at: history, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "")
        var target = history.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-broken-\(stamp).json")
        var n = 2
        while fm.fileExists(atPath: target.path) {
            target = history.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-broken-\(stamp)-\(n).json"); n += 1
        }
        try fm.moveItem(at: url, to: target)
    }

    /// Writes the entry (atomically) unless a pilot file is there. `replace` is the owner's "Rewrite again": it may replace an
    /// earlier auto file (kept in `<refined>/../auto-history/<word>-v<N>.json`), never a pilot file. A zero-byte or unreadable file that
    /// claims to be nothing is moved to auto-history first; one that claims to be a pilot file is left alone.
    /// `word` is the key (the file name); `display` is the spelling written inside the file.
    public static func write(_ draft: RewriteDraft, word: String, display: String? = nil, library: RefinedLibrary, rules: RewriteRules, replace: Bool,
                             now: Date = Date()) throws -> WriteResult {
        guard let folder = library.folder, let url = library.fileURL(for: word) else { return .alreadyThere }
        // Several words are written at once: one writer at a time in the refined folder and auto-history.
        return try RewriteFileLock.shared.withLock {
            try writeLocked(draft, word: word, display: display, url: url, folder: folder, rules: rules, replace: replace, now: now)
        }
    }

    private static func writeLocked(_ draft: RewriteDraft, word: String, display: String?, url: URL, folder: URL, rules: RewriteRules,
                                    replace: Bool, now: Date) throws -> WriteResult {
        let fm = FileManager.default
        var version = 1
        switch state(at: url) {
        case nil: break
        case .pilot, .brokenPilot: return .pilotFileExists
        case .junk: try moveAside(url, in: folder, now: now)
        case .auto(let v):
            guard replace else { return .alreadyThere }
            version = v + 1
            let history = historyFolder(for: folder)
            try fm.createDirectory(at: history, withIntermediateDirectories: true)
            let keep = history.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-v\(v).json")
            if !fm.fileExists(atPath: keep.path) { try fm.copyItem(at: url, to: keep) }
        }
        var obj = draft.object
        obj["word"] = display ?? word
        obj["round"] = round
        obj["version"] = version
        obj["provenance"] = provenance(draft: draft, rules: rules, now: now)
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        // Last look: a pilot file that arrived while the rewrite ran (a sync) wins.
        switch state(at: url) {
        case .pilot?, .brokenPilot?: return .pilotFileExists
        default: break
        }
        try data.write(to: url, options: .atomic)
        return .written(version: version)
    }

    static func provenance(draft: RewriteDraft, rules: RewriteRules, now: Date) -> [String: Any] {
        var out: [String: Any] = [
            "provider": draft.provider.rawValue,
            "rules_version": rules.version,
            "rules_hash": rules.hash,
            "created": ISO8601DateFormatter().string(from: now),
            "seconds": (draft.seconds * 10).rounded() / 10,
            "calls": draft.calls,
        ]
        if !draft.repairs.isEmpty { out["repairs"] = draft.repairs }
        if let models = draft.fastModels {
            out["pipeline"] = draft.object["spec_version"] as? String == "new-ace-v1" ? "new-ace-v1" : "compact-v1"
            out["models"] = models
            out["providers"] = draft.fastProviders
        }
        if let c = draft.coverage { out["coverage"] = c }
        return out
    }

}

/// One process-wide lock around writes into the refined folder, auto-history, the job list and the rewrite log, so
/// rewrites that finish at the same moment never interleave a write.
final class RewriteFileLock: @unchecked Sendable {
    static let shared = RewriteFileLock()
    private let lock = NSLock()
    func withLock<T>(_ body: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try body() }
}

// MARK: Priority: the AI reference box goes first

/// Counts explicit, owner-driven AI requests (the reference box, "Ask AI for a harder one"). Every rewrite job waits
/// before each of its calls until none is running, so rewrites (however many run at once) never delay an answer the owner is waiting for.
public final class AIPriorityGate: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    public init() {}
    public static let shared = AIPriorityGate()

    public func begin() { lock.lock(); active += 1; lock.unlock() }
    public func end() { lock.lock(); active = max(0, active - 1); lock.unlock() }
    public var isBusy: Bool { lock.lock(); defer { lock.unlock() }; return active > 0 }

    /// Returns when no foreground request is running (or the task is cancelled).
    public func waitUntilIdle(poll: Duration = .milliseconds(200)) async {
        while isBusy, !Task.isCancelled { try? await Task.sleep(for: poll) }
    }
}

// MARK: Jobs and the queue

/// One word waiting for its rewrite. No dictionary text: the word and when to try again.
public struct RewriteJob: Codable, Equatable, Sendable {
    /// The normalized headword (`RewriteCoordinator.key(for:)`): one job and one file per word however it is spelled.
    public var word: String
    /// The spelling the owner met the word in, when it differs from the key (café, o’clock): what the provider is shown.
    public var spelling: String?
    public var attempts = 0
    public var nextAttempt: Date?
    public var createdAt: Date
    /// The owner pressed "Rewrite again" (or "Rewrite this word"): runs even when automatic rewriting is off, and may replace an auto file.
    public var force = false
    /// "Rewrite again" was pressed while this word was being rewritten: one more rewrite follows (never more than one).
    public var followUp = false
    public init(word: String, createdAt: Date, force: Bool = false, spelling: String? = nil) {
        self.word = word; self.createdAt = createdAt; self.force = force; self.spelling = spelling
    }

    enum CodingKeys: String, CodingKey { case word, spelling, attempts, nextAttempt, createdAt, force, followUp }

    // Job files written by earlier builds have none of the newer keys.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        word = try c.decode(String.self, forKey: .word)
        spelling = try c.decodeIfPresent(String.self, forKey: .spelling)
        attempts = try c.decodeIfPresent(Int.self, forKey: .attempts) ?? 0
        nextAttempt = try c.decodeIfPresent(Date.self, forKey: .nextAttempt)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        force = try c.decodeIfPresent(Bool.self, forKey: .force) ?? false
        followUp = try c.decodeIfPresent(Bool.self, forKey: .followUp) ?? false
    }
}

/// What the UI shows for a word.
public enum RewriteStatus: Equatable, Sendable {
    case queued
    case running(RewriteStage)
    /// Could not finish (providers at their limit, offline): tries again at this time.
    case retryLater(Date)
    /// Automatic rewriting is off: the job waits and continues when it is turned back on.
    case paused
    /// The optional custom rules directory is incomplete.
    case needsRules
    case done(provider: AIProviderID)
    /// Nothing to rewrite from (no entry text), or a pilot file is there.
    case skipped
    /// refined/<word>.json says it is a pilot file but does not read: left exactly as it is.
    case pilotFileBroken
}

public struct RewriteConfig: Sendable {
    public var refinedFolder: @Sendable () -> URL?
    public var rules: @Sendable () -> RewriteRules?
    public var chain: @Sendable () -> AIProviderChain
    /// The owner's Korean–English and NOAD text for the word, read in-process when the job runs.
    public var sources: @Sendable (String) async -> RewriteSources
    /// Settings ▸ Rewrite new words automatically.
    public var enabled: @Sendable () -> Bool
    public var jobsFile: URL?
    /// One line per finished or failed attempt (word, outcome, why in field names only): never the prompt or the answer.
    public var logFile: URL? = nil
    /// Seconds to wait after the 1st, 2nd, … failure (the last one repeats).
    public var backoff: [TimeInterval]
    public var callTimeout: TimeInterval
    public var gate: AIPriorityGate
    public var now: @Sendable () -> Date
    public var onStatus: @Sendable (String, RewriteStatus?) -> Void

    public init(refinedFolder: @escaping @Sendable () -> URL?, rules: @escaping @Sendable () -> RewriteRules?,
                chain: @escaping @Sendable () -> AIProviderChain, sources: @escaping @Sendable (String) async -> RewriteSources,
                enabled: @escaping @Sendable () -> Bool = { false }, jobsFile: URL? = nil,
                backoff: [TimeInterval] = [300, 900, 3600, 4 * 3600, 6 * 3600], callTimeout: TimeInterval = 180,
                gate: AIPriorityGate = .shared, now: @escaping @Sendable () -> Date = { Date() },
                onStatus: @escaping @Sendable (String, RewriteStatus?) -> Void = { _, _ in }) {
        self.refinedFolder = refinedFolder; self.rules = rules; self.chain = chain; self.sources = sources; self.enabled = enabled
        self.jobsFile = jobsFile; self.backoff = backoff; self.callTimeout = callTimeout; self.gate = gate; self.now = now; self.onStatus = onStatus
    }
}

/// The rewrite tasks and the scheduler, reachable without awaiting the actor (quit). `stopped` keeps a cancelled coordinator
/// from starting new jobs until the owner (or a launch) asks again.
final class RewriteTaskHandles: @unchecked Sendable {
    private let lock = NSLock()
    private var tasks: [Int: Task<Void, Never>] = [:]
    private var stopped = false
    var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func add(_ id: Int, _ t: Task<Void, Never>) { lock.lock(); tasks[id] = t; lock.unlock() }
    func remove(_ id: Int) { lock.lock(); tasks[id] = nil; lock.unlock() }
    func restart() { lock.lock(); stopped = false; lock.unlock() }
    func cancel() {
        lock.lock(); stopped = true; let all = Array(tasks.values); tasks = [:]; lock.unlock()
        for t in all { t.cancel() }
    }
}

/// Each word's rewrite is its own job and starts right away: there is no line and no limit on how many run at once, and one slow
/// or failing word never holds up another (a provider at its limit is handled per job: retry later with backoff). Deduped by normalized headword (one job per word, never two at once), cached forever (the
/// refined file is the cache), retried with backoff, resumed on launch from the job list, cancelled when the app quits.
public actor RewriteCoordinator {
    public nonisolated let config: RewriteConfig
    private var jobs: [String: RewriteJob] = [:]
    private var order: [String] = []
    /// The words being worked on now, with their task ids.
    private var active: [String: Int] = [:]
    /// Wakes up for retry times and the setting; job starts and ends do not need it.
    private var pump: Task<Void, Never>?
    private var statuses: [String: RewriteStatus] = [:]
    /// Tests: how many rewrites ran, and the most that ever ran at once.
    public private(set) var lastFailure: [String: String] = [:]
    public private(set) var jobsRun = 0
    public private(set) var peakRunning = 0
    private var running = 0

    public init(config: RewriteConfig) {
        self.config = config
        if let url = config.jobsFile, let data = try? Data(contentsOf: url) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            if let list = try? dec.decode([RewriteJob].self, from: data) {
                for var j in list {
                    // Jobs saved under another spelling of the same word (o’clock / o'clock) are one job.
                    let k = Self.key(for: j.word) ?? j.word.lowercased()
                    if var known = jobs[k] { known.force = known.force || j.force; jobs[k] = known; continue }
                    if j.word != k, j.spelling == nil { j.spelling = j.word }
                    j.word = k
                    jobs[k] = j; order.append(k)
                }
            }
        }
    }

    /// A key a refined file can have: a plain Latin headword, no path pieces, no Hangul, no phrase page.
    /// Case, accents, curly vs straight apostrophes and quotes are folded, so one word never gets two jobs or two files.
    public static func key(for word: String) -> String? {
        let k = TextNormalization.rewriteKey(word)
        guard !k.isEmpty, k.count <= 60, !k.contains("/"), !k.contains(".."), !TextNormalization.containsHangul(k),
              k.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == "." }), k.contains(where: \.isLetter) else { return nil }
        return k
    }

    public func status(of word: String) -> RewriteStatus? { Self.key(for: word).flatMap { statuses[$0] } }
    /// Something is being rewritten, or a job is waiting for its retry time.
    public func isWorking() -> Bool { pump != nil || !active.isEmpty }
    public func pendingWords() -> [String] { order.filter { jobs[$0] != nil } }
    /// The words being rewritten right now.
    public func runningWords() -> [String] { order.filter { active[$0] != nil } }
    public func job(_ word: String) -> RewriteJob? { Self.key(for: word).flatMap { jobs[$0] } }
    /// "Rewrite again" was pressed while the word was being rewritten: one more rewrite will follow.
    public func followUpPending(_ word: String) -> Bool { job(word)?.followUp ?? false }

    private func library() -> RefinedLibrary { RefinedLibrary(folder: config.refinedFolder()) }

    private func set(_ word: String, _ s: RewriteStatus?) {
        statuses[word] = s
        config.onStatus(word, s)
    }

    private func newJob(_ key: String, word: String, force: Bool) -> RewriteJob {
        var j = RewriteJob(word: key, createdAt: config.now(), force: force)
        let spelled = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if spelled != key, !spelled.isEmpty { j.spelling = spelled }
        return j
    }

    /// The owner opened `word` and stayed. Starts its rewrite unless a refined file exists or a job for it is already known.
    /// Returns false when nothing was started or queued.
    @discardableResult
    public func enqueue(_ word: String, force: Bool = false) -> Bool {
        guard let key = Self.key(for: word) else { return false }
        let state = library().fileURL(for: key).flatMap { AutoEntryFile.state(at: $0) }
        switch state {
        case .pilot?: return false   // a pilot file is never touched
        case .brokenPilot?:
            // It says it is a pilot file but does not read: leave it exactly as it is, and say so quietly.
            set(key, .pilotFileBroken); return false
        default: break
        }
        if var j = jobs[key] {
            // Already known (waiting to start, running or waiting to retry).
            guard force else { return false }
            if active[key] != nil {
                // "Rewrite again" while it runs: exactly one follow-up, started when this one is done.
                j.followUp = true
                jobs[key] = j; save(); return true
            }
            // "Rewrite again" / "Try now" makes it due and forced.
            j.force = true; j.nextAttempt = nil
            jobs[key] = j
            save(); set(key, .queued); kick(); return true
        }
        if case .auto? = state, !force { return false }
        guard force || config.enabled() else { return false }
        jobs[key] = newJob(key, word: word, force: force)
        order.append(key)
        save()
        set(key, .queued)
        kick()
        return true
    }

    /// Launch: pick up the jobs left from last time.
    public func resume() {
        let now = config.now()
        for key in order where statuses[key] == nil {
            guard let j = jobs[key] else { continue }
            if let at = j.nextAttempt, at > now { set(key, .retryLater(at)) } else { set(key, .queued) }
        }
        syncPaused()
        if !jobs.isEmpty { kick() }
    }

    /// Settings ▸ Rewrite new words automatically changed: jobs waiting for it show as paused, or are picked up again.
    public func refresh() {
        syncPaused()
        if !jobs.isEmpty { kick() }
    }

    /// Jobs the owner did not force wait while automatic rewriting is off (status "paused") and are picked up when it is on.
    private func syncPaused() {
        let enabled = config.enabled(), now = config.now()
        for key in order {
            guard let j = jobs[key], active[key] == nil else { continue }
            if !j.force && !enabled {
                switch statuses[key] {
                case .paused?: continue
                case .retryLater(let at)?: if at > now { continue }
                default: break
                }
                set(key, .paused)
            } else if statuses[key] == .paused {
                set(key, .queued)
            }
        }
    }

    /// The app is quitting: every running job stops (its CLI is killed) and stays on the list for the next launch.
    public func cancelAll() {
        pump?.cancel()
        pump = nil
        handles.cancel()
    }

    /// The same from outside the actor, for `applicationWillTerminate` (which cannot await).
    public nonisolated func cancelNow() { handles.cancel() }

    /// Waits until nothing is running and no job waits for a retry time (tests).
    public func waitUntilIdle() async {
        while pump != nil || !active.isEmpty {
            if let p = pump { await p.value } else { try? await Task.sleep(for: .milliseconds(5)) }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private var taskID = 0
    private let handles = RewriteTaskHandles()

    /// Starts every due job there is room for, and the scheduler when a job waits for a time.
    private func kick() {
        handles.restart()
        fill()
        startPump()
    }

    /// A job may start: forced or the setting is on, its retry time has come, and it is not running already.
    private func isDue(_ j: RewriteJob, now: Date, enabled: Bool) -> Bool {
        active[j.word] == nil && (j.force || enabled) && (j.nextAttempt.map { $0 <= now } ?? true)
    }

    /// Starts every due job that is not running yet, each as its own task.
    private func fill() {
        guard !handles.isStopped else { return }
        let now = config.now(), enabled = config.enabled()
        for job in order.compactMap({ jobs[$0] }) where isDue(job, now: now, enabled: enabled) {
            taskID += 1
            let id = taskID, key = job.word
            active[key] = id
            let t = Task<Void, Never> { [weak self] in
                guard let self else { return }
                await self.run(job)
                await self.ended(key, id)
            }
            handles.add(id, t)
        }
    }

    /// A job's task is over (written, skipped, failed or cancelled): a follow-up waiting on it starts now.
    private func ended(_ key: String, _ id: Int) {
        handles.remove(id)
        if active[key] == id { active[key] = nil }
        fill()
        if !jobs.isEmpty { startPump() }
    }

    private func startPump() {
        guard pump == nil, !handles.isStopped else { return }
        taskID += 1
        let id = taskID
        let t = Task<Void, Never> { [weak self] in if let s = self { await s.loop(id) } }
        pump = t
        pumpID = id
        handles.add(id, t)
    }

    private var pumpID = 0
    private func endPump(_ id: Int) { if pumpID == id { pump = nil; handles.remove(id) } }

    /// The scheduler: starts jobs whose retry time has come, keeps paused statuses right, and ends when nothing is
    /// running and nothing waits for a time (a new enqueue, or refresh() when the setting comes back, starts it again).
    private func loop(_ id: Int) async {
        defer { endPump(id) }
        while !Task.isCancelled, !handles.isStopped {
            fill()
            syncPaused()
            let enabled = config.enabled()
            let waits = jobs.values.filter { active[$0.word] == nil && ($0.force || enabled) }.compactMap(\.nextAttempt)
            if active.isEmpty && waits.isEmpty { return }
            let delay = waits.min().map { max(0.01, min($0.timeIntervalSince(config.now()), 1)) } ?? 1
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    /// Removes the job; true when a follow-up ("Rewrite again" pressed meanwhile) was waiting on it.
    @discardableResult
    private func finish(_ key: String) -> Bool {
        let again = jobs[key]?.followUp ?? false
        jobs[key] = nil
        order.removeAll { $0 == key }
        save()
        return again
    }

    /// The one follow-up: a forced rewrite that starts as soon as the one that just ended is over.
    private func queueFollowUp(_ key: String, spelling: String?) {
        var j = RewriteJob(word: key, createdAt: config.now(), force: true)
        j.spelling = spelling
        jobs[key] = j
        order.append(key)
        save()
        set(key, .queued)
    }

    private func logLine(_ key: String, _ text: String) {
        guard let url = config.logFile else { return }
        let line = "\(ISO8601DateFormatter().string(from: config.now())) \(key) \(text)\n"
        RewriteFileLock.shared.withLock {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let h = try? FileHandle(forWritingTo: url) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)); try? h.close() } else { try? Data(line.utf8).write(to: url) }
        }
    }

    private func fail(_ key: String, retryAt hint: Date?, why: String) {
        lastFailure[key] = why
        logLine(key, "will-retry: \(why)")
        guard var j = jobs[key] else { return }
        j.attempts += 1
        // A follow-up pressed during a failed run turns the retry into the forced rewrite it asked for.
        if j.followUp { j.followUp = false; j.force = true }
        let b = config.backoff
        let wait = b.isEmpty ? 300 : b[min(j.attempts - 1, b.count - 1)]
        var at = config.now().addingTimeInterval(wait)
        if let hint, hint > at { at = hint }
        j.nextAttempt = at
        jobs[key] = j
        save()
        set(key, .retryLater(at))
    }

    private func run(_ original: RewriteJob) async {
        let job = original
        let key = job.word
        let display = job.spelling ?? key
        let lib = library()
        let url = lib.fileURL(for: key)
        // Preserve any entry added by another process while this task was running.
        switch url.flatMap({ AutoEntryFile.state(at: $0) }) {
        case .pilot?: finish(key); set(key, .skipped); return
        case .brokenPilot?: finish(key); set(key, .pilotFileBroken); return
        case .auto?:
            if !job.force { finish(key); set(key, .skipped); return }
        default: break
        }
        guard let rules = config.rules() else {
            // Nothing is lost: the job waits for the rules folder (checked again in 10 minutes and at every launch).
            var j = job; j.nextAttempt = config.now().addingTimeInterval(600); jobs[key] = j; save()
            set(key, .needsRules); return
        }
        running += 1; jobsRun += 1; peakRunning = max(peakRunning, running)
        defer { running -= 1 }
        set(key, .running(.writing))
        await config.gate.waitUntilIdle()
        if Task.isCancelled { set(key, .queued); return }
        let sources = await config.sources(display)
        if sources.isEmpty { finish(key); set(key, .skipped); return }
        let rewriter = AutoRewriter(chain: config.chain(), rules: rules, timeout: config.callTimeout)
        let report = config.onStatus
        let gate = config.gate
        do {
            let draft = try await rewriter.run(word: display, sources: sources,
                                               stage: { report(key, .running($0)) },
                                               beforeCall: { await gate.waitUntilIdle() })
            let result = try AutoEntryFile.write(draft, word: key, display: display, library: lib, rules: rules, replace: job.force, now: config.now())
            let again = finish(key)
            switch result {
            case .written(let v):
                logLine(key, "written v\(v) provider=\(draft.provider.rawValue) calls=\(draft.calls) repairs=\(draft.repairs.count) seconds=\(Int(draft.seconds))")
                set(key, .done(provider: draft.provider))
                if again { queueFollowUp(key, spelling: job.spelling) }
            case .alreadyThere:
                set(key, .skipped)
                if again { queueFollowUp(key, spelling: job.spelling) }
            case .pilotFileExists:
                if let u = url, AutoEntryFile.state(at: u) == .brokenPilot { set(key, .pilotFileBroken) } else { set(key, .skipped) }
            }
        } catch is CancellationError {
            set(key, .queued)   // stays on the list, no attempt counted
        } catch let f as RewriteFailure {
            switch f {
            case .providersUnavailable(let why, let at): fail(key, retryAt: at, why: why)
            case .invalid(let problems): fail(key, retryAt: nil, why: "invalid JSON: " + problems.prefix(8).joined(separator: "; "))
            case .noRules: set(key, .needsRules)
            case .noSources: finish(key); set(key, .skipped)
            }
        } catch {
            fail(key, retryAt: nil, why: "\(error)")
        }
    }

    private func save() {
        guard let url = config.jobsFile else { return }
        let list = order.compactMap { jobs[$0] }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? enc.encode(list) else { return }
        RewriteFileLock.shared.withLock {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }
}
