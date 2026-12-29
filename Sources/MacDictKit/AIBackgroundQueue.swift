import Foundation

/// Answers the background features already got, per entry and version (ai-cache.json), so nothing is asked twice.
/// Holds only small derived values (difficulty levels per sense anchor, the order of related headwords),
/// never dictionary text.
public final class AIResultCache: @unchecked Sendable {
    public let url: URL?
    /// Oldest entries go first past this many.
    public let capacity: Int
    private let lock = NSLock()
    private var entries: [String: Item] = [:]

    struct Item: Codable { var value: String; var at: Date }

    /// `url` nil: in memory only.
    public init(url: URL?, capacity: Int = 5000) {
        self.url = url
        self.capacity = capacity
        if let url, let data = try? Data(contentsOf: url) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            entries = (try? dec.decode([String: Item].self, from: data)) ?? [:]
        }
    }

    public static let shared = AIResultCache(url: AIState.directory.appendingPathComponent("ai-cache.json"))

    public func value(_ key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return entries[key]?.value
    }

    public func set(_ key: String, _ value: String) {
        lock.lock()
        entries[key] = Item(value: value, at: Date())
        if entries.count > capacity {
            for k in entries.sorted(by: { $0.value.at < $1.value.at }).prefix(entries.count - capacity).map(\.key) { entries[k] = nil }
        }
        let snapshot = entries
        lock.unlock()
        guard let url else { return }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    public var count: Int { lock.lock(); defer { lock.unlock() }; return entries.count }
}

/// Difficulty dots and related-word ordering go through here: one job at a time, cache first, and a job
/// whose entry is no longer on screen when its turn comes is dropped without asking anyone.
public actor AIBackgroundQueue {
    public let cache: AIResultCache
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    /// Tests: the most jobs that ever ran at once, and how many ran at all.
    public private(set) var peakRunning = 0
    public private(set) var jobsRun = 0
    private var running = 0

    public init(cache: AIResultCache = AIResultCache(url: nil)) { self.cache = cache }

    public static let shared = AIBackgroundQueue(cache: .shared)

    /// The cached value for `key`, or the job's (then cached). `force` asks again (Refresh).
    /// Throws `CancellationError` when the task was cancelled or `isCurrent` says the entry is gone.
    public func run<T: Codable & Sendable>(key: String, force: Bool = false,
                                           isCurrent: @escaping @Sendable () async -> Bool = { true },
                                           job: @escaping @Sendable () async throws -> T) async throws -> T {
        if !force, let hit = cached(key, as: T.self) { return hit }
        await acquire()
        defer { release() }
        if !force, let hit = cached(key, as: T.self) { return hit }
        try Task.checkCancellation()
        guard await isCurrent() else { throw CancellationError() }
        running += 1; jobsRun += 1
        peakRunning = max(peakRunning, running)
        defer { running -= 1 }
        let value = try await job()
        if let data = try? JSONEncoder().encode(value), let s = String(data: data, encoding: .utf8) { cache.set(key, s) }
        return value
    }

    private func cached<T: Decodable>(_ key: String, as: T.Type) -> T? {
        guard let s = cache.value(key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: Data(s.utf8))
    }

    private func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }
}
