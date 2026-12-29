import Foundation

/// The path of recursive lookups that started from one typed word:
/// fault › 결함 › 흠. Typing a new word starts a new trail; looking up from inside an entry extends it.
public struct LookupTrail: Sendable, Hashable {
    public struct Step: Sendable, Hashable {
        public var query: String
        /// Dictionaries override used for this step, if any ("Open in Korean–English").
        public var dictionaries: [DictionaryID]?
        /// "Search exactly" was chosen for this step.
        public var exactOnly: Bool
        public init(query: String, dictionaries: [DictionaryID]? = nil, exactOnly: Bool = false) {
            self.query = query
            self.dictionaries = dictionaries
            self.exactOnly = exactOnly
        }

        public var request: LookupRequest {
            LookupRequest(query: query, exactOnly: exactOnly, dictionaries: dictionaries)
        }
    }

    /// What the trail bar shows: steps, with the middle folded into "… N" when long.
    public enum DisplayItem: Sendable, Hashable {
        case step(index: Int, query: String, isCurrent: Bool)
        case folded(indices: [Int])
    }

    /// Result of asking to look up `query` from the current step.
    public enum PushResult: Sendable, Hashable {
        /// Added as a new step.
        case pushed
        /// Same as the current step; nothing changed.
        case alreadyCurrent
        /// Already earlier in the trail at `index`: offer "Jump back" / "Open again".
        case loop(index: Int)
    }

    public private(set) var steps: [Step] = []
    /// Trails longer than this fold their middle.
    public static let foldThreshold = 4

    public init() {}

    public var current: Step? { steps.last }
    public var root: Step? { steps.first }
    public var canGoBack: Bool { steps.count > 1 }
    public var isEmpty: Bool { steps.isEmpty }

    static func same(_ a: String, _ b: String) -> Bool {
        TextNormalization.foldedKey(a) == TextNormalization.foldedKey(b)
    }

    /// A typed search: starts a new trail rooted at `query`.
    public mutating func start(_ query: String, dictionaries: [DictionaryID]? = nil) {
        steps = [Step(query: query, dictionaries: dictionaries)]
    }

    /// Index of an earlier step with the same word (not counting the current one).
    public func loopIndex(for query: String) -> Int? {
        guard steps.count > 1 else { return nil }
        return steps.dropLast().indices.last { Self.same(steps[$0].query, query) }
    }

    /// Look up from inside the current entry. Loops are reported, not pushed.
    @discardableResult
    public mutating func push(_ query: String, dictionaries: [DictionaryID]? = nil) -> PushResult {
        if steps.isEmpty { start(query, dictionaries: dictionaries); return .pushed }
        if let cur = current, Self.same(cur.query, query) { return .alreadyCurrent }
        if let i = loopIndex(for: query) { return .loop(index: i) }
        steps.append(Step(query: query, dictionaries: dictionaries))
        return .pushed
    }

    /// "Open again": push even though the word is already in the trail.
    public mutating func pushAgain(_ query: String, dictionaries: [DictionaryID]? = nil) {
        steps.append(Step(query: query, dictionaries: dictionaries))
    }

    /// Forward: put a step taken off by `back()` on again.
    public mutating func append(_ step: Step) {
        steps.append(step)
    }

    /// Replace the current step's dictionaries (e.g. "Open in Korean–English" for the same word).
    public mutating func replaceCurrent(with step: Step) {
        guard !steps.isEmpty else { steps = [step]; return }
        steps[steps.count - 1] = step
    }

    /// Back: drop the current step, returning the new current one.
    @discardableResult
    public mutating func back() -> Step? {
        guard steps.count > 1 else { return nil }
        steps.removeLast()
        return current
    }

    /// "Jump back" / clicking a crumb: truncate the trail after `index`.
    @discardableResult
    public mutating func jump(to index: Int) -> Step? {
        guard steps.indices.contains(index) else { return nil }
        steps.removeSubrange((index + 1)...)
        return current
    }

    /// First step, "… N" for the middle, last two steps (fault › … 3 › 흉 › 결점).
    public var displayItems: [DisplayItem] {
        let last = steps.count - 1
        func item(_ i: Int) -> DisplayItem { .step(index: i, query: steps[i].query, isCurrent: i == last) }
        guard steps.count > Self.foldThreshold else { return steps.indices.map(item) }
        let middle = Array(1..<(steps.count - 2))
        return [item(0), .folded(indices: middle), item(last - 1), item(last)]
    }
}
