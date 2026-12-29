import Foundation

/// The bounded acceptance list for the Korean fallback (Tests/fixtures/korean-forms.tsv).
/// Each row: input, the dictionary form(s) that may open first (|-separated), and optional
/// headwords that must also be visible in the rail. Shared by the live test and `macdict-probe forms`.
public enum KoreanFormAcceptance {
    public struct Row: Sendable, Hashable {
        public var input: String
        public var opens: [String]
        public var alsoVisible: [String]
    }

    public static func parse(_ tsv: String) -> [Row] {
        tsv.split(separator: "\n").compactMap { line in
            let l = line.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty, !l.hasPrefix("#") else { return nil }
            let cols = l.split(separator: "\t", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard cols.count >= 2 else { return nil }
            let also = cols.count > 2 ? cols[2].split(separator: " ").map(String.init) : []
            return Row(input: cols[0], opens: cols[1].split(separator: "|").map(String.init), alsoVisible: also)
        }
    }

    /// The dictionary form shown for the entry that opens first (공부했다 → 공부하다, inside 공부).
    public static func openedForm(_ o: LookupOutcome) -> String? {
        guard let item = o.defaultItem() else { return nil }
        return o.banner(for: item)?.headword ?? item.headword
    }

    /// Nil when the row passes, otherwise what went wrong.
    public static func failure(_ row: Row, outcome o: LookupOutcome) -> String? {
        guard let opened = openedForm(o) else { return "\(row.input): No entry (expected \(row.opens.joined(separator: "|")))" }
        guard row.opens.contains(opened) else { return "\(row.input): opened \(opened), expected \(row.opens.joined(separator: "|"))" }
        if let item = o.defaultItem(), LookupEngine.isCrossReferenceStub(o.record(for: item)) {
            return "\(row.input): opened a cross-reference stub"
        }
        let visible = Set(o.groups.flatMap(\.visibleItems).map { item in o.banner(for: item)?.headword ?? item.headword })
        let missing = row.alsoVisible.filter { !visible.contains($0) }
        if !missing.isEmpty { return "\(row.input): \(missing.joined(separator: ", ")) not visible in the rail" }
        return nil
    }
}
