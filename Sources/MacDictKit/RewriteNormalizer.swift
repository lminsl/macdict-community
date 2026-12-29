import Foundation

/// Repairs the format slips the AI makes in a rewrite, deterministically, before the strict validator runs.
/// It fixes types and flags only and never invents dictionary content (no glosses, examples, patterns or sources); more-sense
/// items are reshaped to {label, gloss_ko} with source tags and pipeline notes taken out.
/// Every repair is recorded (grouped, with a count) so it can go into the entry's provenance as `"repairs"`.
public enum RewriteNormalizer {
    public struct Result: @unchecked Sendable {
        public var object: [String: Any]
        public var repairs: [String]
    }

    public static func normalize(_ input: [String: Any]) -> Result {
        var obj = input
        var log: [String: Int] = [:]
        var order: [String] = []
        func note(_ s: String) { if log[s] == nil { order.append(s) }; log[s, default: 0] += 1 }

        // MARK: type coercions
        func asInt(_ v: Any?) -> Int? {
            if v is Bool { return nil }
            if let i = v as? Int { return i }
            if let d = v as? Double, d == d.rounded(), abs(d) < 1e9 { return Int(d) }
            if let s = v as? String {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if let i = Int(t) { return i }
                if let d = Double(t), d == d.rounded(), abs(d) < 1e9 { return Int(d) }
            }
            return nil
        }
        func asBool(_ v: Any?) -> Bool? {
            guard let s = v as? String else { return nil }
            switch s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() { case "true", "yes": return true; case "false", "no": return false; default: return nil }
        }
        func scalarString(_ v: Any) -> String? {
            if let s = v as? String { return s }
            if v is Bool { return nil }
            if let i = v as? Int { return String(i) }
            if let d = v as? Double { return d == d.rounded() ? String(Int(d)) : String(d) }
            return nil
        }
        /// A list where a list is expected: a bare scalar becomes a one-element list, null or a missing key becomes [].
        func listify(_ dict: inout [String: Any], _ key: String, _ label: String, fillMissing: Bool) {
            let v = dict[key]
            if v == nil { if fillMissing { dict[key] = [Any](); note("\(label): missing, filled with []") }; return }
            if v is NSNull { dict[key] = [Any](); note("\(label): null became []"); return }
            if v is [Any] { return }
            if let s = v as? String { dict[key] = s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [Any]() : [s]; note("\(label): string wrapped in a list"); return }
            if v is [String: Any] { dict[key] = [v!]; note("\(label): object wrapped in a list"); return }
            if let s = v.flatMap(scalarString) { dict[key] = [s]; note("\(label): number wrapped in a list") }
        }
        /// A string where a string is expected: numbers and lists of strings are flattened, null drops an optional key.
        func stringify(_ dict: inout [String: Any], _ key: String, _ label: String) {
            guard let v = dict[key], !(v is String) else { return }
            if v is NSNull { dict[key] = nil; note("\(label): null removed"); return }
            if let s = scalarString(v) { dict[key] = s; note("\(label): number became a string"); return }
            if let l = v as? [Any] {
                let parts = l.compactMap { scalarString($0) }
                if parts.count == l.count { dict[key] = parts.joined(separator: ", "); note("\(label): list joined into a string") }
            }
        }
        func dictList(_ dict: inout [String: Any], _ key: String, _ label: String) {
            if let d = dict[key] as? [String: Any] { dict[key] = [d]; note("\(label): object wrapped in a list") }
        }

        listify(&obj, "noad_flaws", "noad_flaws", fillMissing: false)

        if var entries = obj["entries"] as? [Any] {
            for ei in entries.indices {
                guard var entry = entries[ei] as? [String: Any] else { continue }
                if let i = asInt(entry["homograph"]) {
                    if !(entry["homograph"] is Int) { entry["homograph"] = i; note("entries[].homograph: made an integer") }
                } else if entry["homograph"] == nil || entry["homograph"] is NSNull {
                    entry["homograph"] = ei + 1; note("entries[].homograph: missing, numbered by position")
                }
                stringify(&entry, "pos", "entries[].pos")
                listify(&entry, "more_senses", "entries[].more_senses", fillMissing: false)
                // Every more-sense item as {label, gloss_ko}: the English phrase and its Korean, without source tags,
                // sense numbers or pipeline notes (the reader shows exactly these two fields).
                if let items = entry["more_senses"] as? [Any] {
                    let headword = (obj["word"] as? String) ?? ""
                    var fixed: [Any] = []
                    for item in items {
                        guard let m = RefinedEntry.MoreSense.from(item), let line = LearningText.moreLine(m, headword: headword) else {
                            note("entries[].more_senses[]: dropped an item with no learner text"); continue
                        }
                        var d: [String: Any] = ["label": line.label, "gloss_ko": line.gloss]
                        if !line.register.isEmpty { d["register"] = line.register }
                        if let old = item as? [String: Any] {
                            for k in ["cite", "ke_map"] where old[k] != nil { d[k] = old[k] }
                        }
                        let same = (item as? [String: Any]).map { o in
                            (o["label"] as? String) == line.label && (o["gloss_ko"] as? String) == line.gloss
                                && Set(o.keys).isSubset(of: ["label", "gloss_ko", "register", "cite", "ke_map"])
                        } ?? false
                        if !same { note("entries[].more_senses[]: normalized to {label, gloss_ko}") }
                        fixed.append(same ? item : d)
                    }
                    entry["more_senses"] = fixed
                }
                listify(&entry, "dropped", "entries[].dropped", fillMissing: false)
                dictList(&entry, "senses", "entries[].senses")
                if var senses = entry["senses"] as? [Any] {
                    for si in senses.indices {
                        guard var s = senses[si] as? [String: Any] else { continue }
                        if let n = asInt(s["n"]), !(s["n"] is Int) { s["n"] = n; note("senses[].n: made an integer") }
                        for key in ["pattern", "gloss_ko", "note_ko", "closest_word", "meant_meaning", "changed"] { stringify(&s, key, "senses[].\(key)") }
                        stringify(&s, "register", "senses[].register")
                        listify(&s, "cite", "senses[].cite", fillMissing: false)
                        listify(&s, "ke_map", "senses[].ke_map", fillMissing: true)
                        if var km = s["ke_map"] as? [Any], km.contains(where: { !($0 is String) }) {
                            let fixed = km.compactMap { scalarString($0) }
                            if fixed.count == km.count { km = fixed; s["ke_map"] = km; note("senses[].ke_map: numbers became strings") }
                        }
                        if let b = asBool(s["one_to_one"]) { s["one_to_one"] = b; note("senses[].one_to_one: string became a boolean") }
                        dictList(&s, "gloss_check", "senses[].gloss_check")
                        if s["gloss_check"] == nil || s["gloss_check"] is NSNull { s["gloss_check"] = [Any](); note("senses[].gloss_check: missing, filled with []") }
                        if var checks = s["gloss_check"] as? [Any] {
                            for ci in checks.indices {
                                guard var c = checks[ci] as? [String: Any] else { continue }
                                // Same value under another common key name (a rename, not new content).
                                if (c["ko"] as? String ?? "").isEmpty, let alt = ["word", "korean", "gloss", "gloss_ko"].lazy.compactMap({ c[$0] as? String }).first(where: { !$0.isEmpty }) {
                                    c["ko"] = alt; note("senses[].gloss_check[].ko: taken from another key name")
                                }
                                if (c["verdict"] as? String ?? "").isEmpty, let alt = ["result", "judgment", "judgement", "status"].lazy.compactMap({ c[$0] as? String }).first(where: { !$0.isEmpty }) {
                                    c["verdict"] = alt; note("senses[].gloss_check[].verdict: taken from another key name")
                                }
                                checks[ci] = c
                            }
                            s["gloss_check"] = checks
                            // A contradictory flag: one_to_one cannot be true next to an ambiguous check.
                            let ambiguous = checks.contains { (($0 as? [String: Any])?["verdict"] as? String)?.trimmingCharacters(in: .whitespaces).lowercased() == "ambiguous" }
                            if ambiguous, s["one_to_one"] as? Bool == true {
                                s["one_to_one"] = false
                                note("senses[].one_to_one: set to false because gloss_check is ambiguous")
                            }
                        }
                        dictList(&s, "examples", "senses[].examples")
                        if var examples = s["examples"] as? [Any] {
                            for xi in examples.indices {
                                guard var x = examples[xi] as? [String: Any] else { continue }
                                for key in ["en", "ko", "en_source", "ko_source", "why"] { stringify(&x, key, "examples[].\(key)") }
                                if x["ko_alternatives"] == nil || x["ko_alternatives"] is NSNull { x["ko_alternatives"] = [Any](); note("examples[].ko_alternatives: missing, filled with []") }
                                dictList(&x, "ko_alternatives", "examples[].ko_alternatives")
                                if let alts = x["ko_alternatives"] as? [Any], alts.contains(where: { $0 is String }) {
                                    x["ko_alternatives"] = alts.map { ($0 as? String).map { ["ko": $0] as [String: Any] } ?? $0 }
                                    note("examples[].ko_alternatives: bare strings wrapped as {ko}")
                                }
                                examples[xi] = x
                            }
                            s["examples"] = examples
                        }
                        senses[si] = s
                    }
                    entry["senses"] = senses
                }
                entries[ei] = entry
            }
            obj["entries"] = entries
        }
        let repairs = order.map { log[$0]! > 1 ? "\($0) (x\(log[$0]!))" : $0 }
        return Result(object: obj, repairs: repairs)
    }
}
