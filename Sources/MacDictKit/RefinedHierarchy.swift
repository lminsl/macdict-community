import Foundation

/// A display index is local to one part of speech and homograph. The original integer
/// stays the key for review, cards, known marks, feedback and dictionary anchors.
extension RefinedEntry.Section {
    static func numbered(_ input: [RefinedEntry.Sense]) -> [RefinedEntry.Sense] {
        var output = input
        let occurrences = Dictionary(grouping: input, by: \.n)
        var root: Int?, major = 0, minor = 0
        for i in output.indices {
            let n = output[i].n
            if let parent = output[i].parentN, parent > 0, parent == root, parent < n,
               occurrences[parent]?.count == 1, occurrences[n]?.count == 1 {
                minor += 1
                output[i].displayNumber = "\(major).\(minor)"
            } else {
                // Orphan, non-contiguous or ambiguous links never hide or reorder data.
                output[i].parentN = nil
                root = n
                major += 1
                minor = 0
                output[i].displayNumber = String(major)
            }
        }
        if !output.contains(where: \.isSubsense) {
            for i in output.indices { output[i].displayNumber = String(output[i].n) }
        }
        return output
    }

    /// Older files sometimes name Oxford's hierarchy directly (“NOAD verb 2”, “NOAD verb 2a”).
    /// Only an unambiguous, adjacent source family is evidence of a parent. Never group by gloss,
    /// example tags, shared KE references or similar-looking frames.
    static func legacyParents(_ rows: [[String: Any]]) -> [Int: Int] {
        guard !rows.contains(where: { $0.keys.contains("parent_n") }) else { return [:] }
        var parents = [Int: Int]()
        var root: (key: String, number: Int)?
        for row in rows {
            let citations = (row["cite"] as? [String]) ?? (row["cite"] as? String).map { [$0] } ?? []
            let oxford = citations.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.hasPrefix("noad ") }
            guard let n = row["n"] as? Int, oxford.count == 1, let ref = oxford.first,
                  let match = legacyCitation.firstMatch(in: ref, range: NSRange(ref.startIndex..., in: ref)),
                  let keyRange = Range(match.range(at: 1), in: ref) else { root = nil; continue }
            let key = String(ref[keyRange])
            if match.range(at: 2).location == NSNotFound {
                root = (key, n)
            } else if let current = root, current.key == key {
                parents[n] = current.number
            } else { root = nil }
        }
        return parents
    }

    private static let legacyCitation = try! NSRegularExpression(
        pattern: #"^noad ((?:(?:\d+ )?(?:noun|verb|adjective|adverb|n|v|adj|adv)\.? *)?s?\d+)([a-z]| (?:\(subsense(?: \d+)?\)|bullet \d+))?$"#)
}
