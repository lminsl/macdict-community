import Foundation

/// "Looked up from here": the words looked up from inside an entry (recursively, so 결함 › 흠 reads as a
/// chain) and the web searches made from it. Keys are folded headwords; nothing from the entry is kept.
public struct LookupLog: Sendable, Equatable {
    public enum Child: Sendable, Hashable {
        case word(String)
        case web(String)

        /// How the store keeps it: the word itself, or "web:<query>".
        public var stored: String {
            switch self {
            case .word(let w): w
            case .web(let q): "web:" + q
            }
        }

        public init(stored: String) {
            self = stored.hasPrefix("web:") ? .web(String(stored.dropFirst(4))) : .word(stored)
        }
    }

    /// One line of the panel: a chain of words (결함 › 흠), or a web search ("fault vs defect usage").
    public struct Row: Sendable, Hashable {
        public var chain: [String]
        public var web: String?
        public init(chain: [String] = [], web: String? = nil) { self.chain = chain; self.web = web }
    }

    private(set) var children: [String: [Child]] = [:]

    public init() {}

    public var isEmpty: Bool { children.isEmpty }

    static func key(_ s: String) -> String { TextNormalization.foldedKey(s) }

    /// Returns false when the pair was already there (nothing new to keep).
    @discardableResult
    public mutating func note(_ child: Child, from parent: String) -> Bool {
        let k = Self.key(parent)
        guard !k.isEmpty else { return false }
        var list = children[k] ?? []
        let same: (Child) -> Bool = { c in
            switch (c, child) {
            case (.word(let a), .word(let b)): Self.key(a) == Self.key(b)
            case (.web(let a), .web(let b)): a.trimmingCharacters(in: .whitespaces).lowercased() == b.trimmingCharacters(in: .whitespaces).lowercased()
            default: false
            }
        }
        if case .word(let w) = child, Self.key(w) == k { return false }
        guard !list.contains(where: same) else { return false }
        list.append(child)
        children[k] = list
        return true
    }

    /// Lines for the entry `parent`: each word looked up from it, followed down its own lookups
    /// (결함 › 흠 › 결점), then the web searches made from it. At most `limit` lines.
    public func rows(for parent: String, depth: Int = 4, limit: Int = 8) -> [Row] {
        let root = Self.key(parent)
        var out: [Row] = []
        func walk(_ chain: [String], visited: Set<String>) {
            guard out.count < limit else { return }
            let last = Self.key(chain.last ?? "")
            let next = (children[last] ?? []).compactMap { c -> String? in
                if case .word(let w) = c, !visited.contains(Self.key(w)) { return w }
                return nil
            }
            if next.isEmpty || chain.count >= depth { out.append(Row(chain: chain)); return }
            // Each word looked up further on gets a line of its own (결함 › 흠, 결함 › 결점).
            for w in next { walk(chain + [w], visited: visited.union([Self.key(w)])) }
        }
        for c in children[root] ?? [] {
            if case .word(let w) = c { walk([w], visited: [root, Self.key(w)]) }
        }
        for c in children[root] ?? [] where out.count < limit {
            if case .web(let q) = c { out.append(Row(web: q)) }
        }
        return out
    }
}
