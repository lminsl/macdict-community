import Foundation
import os

// MARK: Providers and what can go wrong

/// Who can answer an AI request, in the owner's order (Settings ▸ AI reference). Default: Codex, then Claude,
/// then the Anthropic API (only when a key is set).
public enum AIProviderID: String, Codable, CaseIterable, Sendable {
    case codex
    case claude
    case anthropicAPI = "api"

    public var displayName: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude"
        case .anthropicAPI: "Anthropic API"
        }
    }

    /// The command-line name, for the CLI providers.
    public var binaryName: String? {
        switch self {
        case .codex: "codex"
        case .claude: "claude"
        case .anthropicAPI: nil
        }
    }
}

/// One provider's failure. Every kind sends the request on to the next provider.
public enum AIProviderFailure: Error, Equatable, Sendable {
    case notFound
    case notSetUp
    case notSignedIn
    case usageLimit(until: Date?)
    case rateLimited(until: Date?)
    case timedOut
    case emptyOutput
    case unreadable
    case offline
    case http(Int)
    case declined
    case failed(String)

    /// A short, prompt-free word for the log.
    public var logKind: String {
        switch self {
        case .notFound: "not-found"
        case .notSetUp: "not-set-up"
        case .notSignedIn: "not-signed-in"
        case .usageLimit: "usage-limit"
        case .rateLimited: "rate-limit"
        case .timedOut: "timeout"
        case .emptyOutput: "empty-output"
        case .unreadable: "unreadable"
        case .offline: "offline"
        case .http(let c): "http-\(c)"
        case .declined: "declined"
        case .failed(let s): "failed(\(s))"
        }
    }

    /// When the provider may be asked again (limits only). With no date in the message: an hour for a
    /// usage limit, five minutes for a rate limit.
    public func cooldown(now: Date) -> Date? {
        switch self {
        case .usageLimit(let until): if let until, until > now { return until } else { return now.addingTimeInterval(3600) }
        case .rateLimited(let until): if let until, until > now { return until } else { return now.addingTimeInterval(300) }
        default: return nil
        }
    }
}

/// Reads usage-limit, rate-limit and sign-in messages out of a CLI's output (exit status aside: Codex can
/// print "You've hit your usage limit" and still exit 0).
public enum AIFailureText {
    static let usagePhrases = ["usage limit", "hit your limit", "limit reached", "out of credits", "credit balance is too low",
                               "exceeded your current quota", "insufficient_quota", "quota exceeded", "purchase more credits"]
    static let ratePhrases = ["rate limit", "rate_limit", "too many requests", "429", "overloaded"]
    static let authPhrases = ["not logged in", "please run /login", "run `codex login`", "codex login", "login required",
                              "please log in", "not signed in", "sign in again", "unauthorized", "authentication_error",
                              "authentication failed", "invalid api key", "invalid x-api-key", "401", "token expired",
                              "refresh token", "logged out"]

    public static func classify(_ text: String, now: Date = Date(), timeZone: TimeZone = .current) -> AIProviderFailure? {
        let t = normalized(text)
        guard !t.isEmpty else { return nil }
        if usagePhrases.contains(where: t.contains) { return .usageLimit(until: resumeDate(in: text, now: now, timeZone: timeZone)) }
        if ratePhrases.contains(where: t.contains) { return .rateLimited(until: resumeDate(in: text, now: now, timeZone: timeZone)) }
        if authPhrases.contains(where: t.contains) { return .notSignedIn }
        return nil
    }

    /// A short answer that is really a limit or sign-in notice (some CLIs print one as the "answer").
    public static func isBareNotice(_ answer: String) -> Bool {
        let t = normalized(answer)
        guard t.count < 400 else { return false }
        let starts = ["you've hit your", "claude ai usage limit", "usage limit", "rate limit", "not logged in", "error:",
                      "5-hour limit", "weekly limit", "you've reached your", "api error"]
        return starts.contains(where: t.hasPrefix) && classify(answer) != nil
    }

    static func normalized(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2019}", with: "'").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "try again at Nov 11th, 2026 2:26 AM", "try again at 2:26 AM", "resets 2am (Asia/Seoul)", "…|1762848000",
    /// "try again in 20 minutes", ISO dates.
    public static func resumeDate(in text: String, now: Date = Date(), timeZone: TimeZone = .current) -> Date? {
        let s = text.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{202F}", with: " ")
        // Full date and time.
        if let m = firstMatch(#"(?i)(?:try again|available again|resets?|retry)(?: after| at| on)?\s+([A-Za-z]{3,9}\.?\s+\d{1,2}(?:st|nd|rd|th)?,?\s+\d{4},?\s+(?:at\s+)?\d{1,2}:\d{2}(?::\d{2})?\s?[AaPp]\.?[Mm]\.?)"#, in: s) {
            let cleaned = m.replacingOccurrences(of: #"(\d)(st|nd|rd|th)"#, with: "$1", options: .regularExpression)
                .replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " at ", with: " ")
                .replacingOccurrences(of: ",", with: "").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            for f in ["MMM d yyyy h:mm a", "MMMM d yyyy h:mm a", "MMM d yyyy h:mm:ss a", "MMMM d yyyy h:mm:ss a", "MMM d yyyy h:mma"] {
                if let d = formatter(f, timeZone).date(from: cleaned) { return d }
            }
        }
        // ISO 8601.
        if let m = firstMatch(#"(?i)(?:try again|resets?|retry)(?: after| at)?\s+(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2})?(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?)"#, in: s) {
            let iso = ISO8601DateFormatter()
            if let d = iso.date(from: m) { return d }
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = iso.date(from: m) { return d }
        }
        // A time of day only: the next time it comes round.
        if let m = firstMatch(#"(?i)(?:try again|resets?|retry)(?: after| at)?\s+(\d{1,2}(?::\d{2})?\s?[ap]\.?m\.?(?:\s*\([A-Za-z_]+/[A-Za-z_/]+\))?)"#, in: s) {
            var tz = timeZone
            if let zone = firstMatch(#"\(([A-Za-z_]+/[A-Za-z_/]+)\)"#, in: m), let z = TimeZone(identifier: zone) { tz = z }
            let time = m.replacingOccurrences(of: #"\s*\(.*\)"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " ", with: "").uppercased()
            for f in ["h:mma", "ha"] {
                if let t = formatter(f, tz).date(from: time) { return nextOccurrence(of: t, after: now, timeZone: tz) }
            }
        }
        // "…limit reached|1762848000" (epoch seconds).
        if let m = firstMatch(#"\|(\d{10})\b"#, in: s), let secs = TimeInterval(m) { return Date(timeIntervalSince1970: secs) }
        // "in 20 minutes".
        if let m = firstMatch(#"(?i)(?:try again|resets?|retry)\s+in\s+(\d+\s*(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?))"#, in: s) {
            let n = Double(m.prefix { $0.isNumber }) ?? 0
            let unit = m.drop { $0.isNumber || $0 == " " }.lowercased()
            let scale: Double = unit.hasPrefix("s") ? 1 : unit.hasPrefix("m") ? 60 : unit.hasPrefix("h") ? 3600 : 86400
            return now.addingTimeInterval(n * scale)
        }
        return nil
    }

    private static func formatter(_ format: String, _ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = format
        f.defaultDate = nil
        return f
    }

    private static func nextOccurrence(of time: Date, after now: Date, timeZone: TimeZone) -> Date? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let hm = cal.dateComponents([.hour, .minute], from: time)
        return cal.nextDate(after: now, matching: DateComponents(hour: hm.hour, minute: hm.minute, second: 0), matchingPolicy: .nextTime)
    }

    private static func firstMatch(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }
}

/// One AI request, whatever provider answers it.
public struct AIRequest: Sendable {
    public var system: String
    public var user: String
    public var maxTokens: Int
    public var timeout: TimeInterval
    /// Claude only: the CLI `--model` alias and the Messages API model id. nil = the account default / `AIReference.model`.
    /// Codex ignores both.
    public var claudeModel: String?
    public var apiModel: String?
    /// Refine uses the CLI default model with a reduced tool set.
    public var isRefine: Bool
    public init(system: String, user: String, maxTokens: Int = 2048, timeout: TimeInterval = 45,
                claudeModel: String? = nil, apiModel: String? = nil, isRefine: Bool = false) {
        self.system = system; self.user = user; self.maxTokens = maxTokens; self.timeout = timeout
        self.claudeModel = claudeModel; self.apiModel = apiModel; self.isRefine = isRefine
    }
}

/// What a feature is asking for: sets the timeout.
public enum AIPurpose: Sendable {
    /// The AI reference box (explicit Ask).
    case reference
    /// "Ask AI for a harder one" (explicit).
    case harder
    /// Difficulty dots and related-word ordering (queued, one at a time).
    case background
    /// Settings ▸ Test.
    case test

    public var timeout: TimeInterval {
        switch self {
        case .reference, .harder: 45
        case .background: 60
        case .test: 30
        }
    }
}

public protocol AIProvider: Sendable {
    var id: AIProviderID { get }
    /// Found on this Mac (binary present / key set). A provider that isn't is skipped quietly.
    var isAvailable: Bool { get }
    /// The answer text, or an `AIProviderFailure` (or `CancellationError`).
    func complete(_ request: AIRequest) async throws -> String
}

// MARK: Finding the CLIs

/// A GUI app has no shell PATH: look in the usual install folders, or where Settings points.
public enum AIBinaryLocator {
    public static func searchDirectories(home: String = NSHomeDirectory()) -> [String] {
        ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
    }

    /// Last resorts after the folders above.
    static func extraCandidates(_ name: String, home: String) -> [String] {
        switch name {
        case "codex": ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"]
        case "claude": ["\(home)/.claude/local/claude"]
        default: []
        }
    }

    /// An override (a file, or a folder holding `name`; "~" expands) wins and is not second-guessed.
    public static func locate(_ name: String, override: String? = nil, home: String = NSHomeDirectory(),
                              directories: [String]? = nil) -> URL? {
        let fm = FileManager.default
        if let o = override?.trimmingCharacters(in: .whitespacesAndNewlines), !o.isEmpty {
            var path = (o as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue { path = (path as NSString).appendingPathComponent(name) }
            return fm.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        let candidates = (directories ?? searchDirectories(home: home)).map { ($0 as NSString).appendingPathComponent(name) }
            + (directories == nil ? extraCandidates(name, home: home) : [])
        return candidates.first { fm.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
}

// MARK: Codex CLI

/// Each word can fan out into several CLI processes. Bound them across all words, including
/// resumed jobs, without taking slots from foreground AI. The CLI timeout starts on admission.
actor RefineProcessPool {
    static let shared = RefineProcessPool(limit: 8)
    private var available: Int
    private var waiters: [(UUID, CheckedContinuation<Void, Error>)] = []
    var waitingCount: Int { waiters.count }

    init(limit: Int) {
        precondition(limit > 0)
        available = limit
    }

    func withSlot<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        if available > 0 {
            available -= 1
        } else {
            let id = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    waiters.append((id, continuation))
                }
            } onCancel: {
                Task { await self.cancel(id) }
            }
        }
        defer {
            if waiters.isEmpty { available += 1 }
            else { waiters.removeFirst().1.resume() }
        }
        // Cancellation can race a direct handoff. Return the slot before launching any child.
        try Task.checkCancellation()
        return try await operation()
    }

    private func cancel(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.0 == id }) else { return }
        waiters.remove(at: index).1.resume(throwing: CancellationError())
    }
}

/// `codex exec` with a read-only sandbox, no git check, no session files, no user config (so no MCP servers
/// from it), no exec-policy rules, JSONL events on stdout and the prompt on stdin.
public struct CodexCLIProvider: AIProvider {
    public let id = AIProviderID.codex
    public var executable: URL?
    public var environment: [String: String]?

    public init(executable: URL?, environment: [String: String]? = nil) {
        self.executable = executable
        self.environment = environment
    }

    public var isAvailable: Bool { executable.map { FileManager.default.isExecutableFile(atPath: $0.path) } ?? false }

    public static let arguments = ["exec", "--skip-git-repo-check", "--sandbox", "read-only", "--ephemeral",
                                   "--ignore-user-config", "--ignore-rules", "--color", "never", "--json", "-"]

    public static let refineModel = "CLI default"

    public static func arguments(for request: AIRequest) -> [String] {
        guard request.isRefine else { return arguments }
        // Keep the stdin marker last. The entry and all of its sources are already in the prompt.
        return Array(arguments.dropLast()) + [
            "--disable", "apps", "--disable", "plugins", "--disable", "shell_tool", "--no-subagents", "-"
        ]
    }

    /// Codex has no system-prompt flag: the instructions go first on stdin.
    public static func stdin(for r: AIRequest) -> Data {
        Data("\(r.system)\n\n\(r.user)\n".utf8)
    }

    public func complete(_ request: AIRequest) async throws -> String {
        guard let executable, isAvailable else { throw AIProviderFailure.notFound }
        @Sendable func run() async throws -> String {
            let outcome = try await runCLI(executable, Self.arguments(for: request), Self.stdin(for: request), environment, request.timeout)
            return try Self.interpret(outcome)
        }
        if request.isRefine && request.system == FastRewrite.system {
            return try await RefineProcessPool.shared.withSlot(run)
        }
        return try await run()
    }

    /// Reads the JSONL events: the last `agent_message` is the answer; `error` / `turn.failed` events,
    /// a non-zero exit, empty output or output that isn't JSON are failures (limits recognised by their text).
    public static func interpret(_ o: CLIOutcome, now: Date = Date()) throws -> String {
        if o.timedOut { throw AIProviderFailure.timedOut }
        var answer: String?
        var errors: [String] = []
        var jsonLines = 0
        for line in o.stdoutText.split(whereSeparator: \.isNewline) {
            let l = line.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty else { continue }
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(l.utf8))) as? [String: Any] else { continue }
            jsonLines += 1
            switch obj["type"] as? String {
            case "item.completed":
                if let item = obj["item"] as? [String: Any], ["agent_message", "assistant_message"].contains(item["type"] as? String ?? ""),
                   let text = item["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    answer = text
                }
            case "error":
                errors.append(obj["message"] as? String ?? "error")
            case "turn.failed":
                errors.append(((obj["error"] as? [String: Any])?["message"] as? String) ?? "turn failed")
            default: break
            }
        }
        if let answer, errors.isEmpty, o.status == 0, !AIFailureText.isBareNotice(answer) {
            return answer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let text = (errors + [o.stderrText] + (jsonLines == 0 ? [o.stdoutText] : []) + [answer ?? ""]).joined(separator: "\n")
        if let f = AIFailureText.classify(text, now: now) { throw f }
        if !errors.isEmpty { throw AIProviderFailure.failed("error event") }
        if o.status != 0 { throw AIProviderFailure.failed("exit \(o.status)") }
        if jsonLines == 0, !o.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw AIProviderFailure.unreadable }
        throw AIProviderFailure.emptyOutput
    }
}

// MARK: Claude Code CLI

/// `claude -p` with JSON output, no tools, no MCP servers, no customizations (safe mode keeps the login),
/// no session persistence, the system prompt as one argument and the question on stdin.
public struct ClaudeCLIProvider: AIProvider {
    public let id = AIProviderID.claude
    public var executable: URL?
    public var environment: [String: String]?

    public init(executable: URL?, environment: [String: String]? = nil) {
        self.executable = executable
        self.environment = environment
    }

    public var isAvailable: Bool { executable.map { FileManager.default.isExecutableFile(atPath: $0.path) } ?? false }

    public static func arguments(system: String, model: String? = nil) -> [String] {
        ["-p", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config", "--safe-mode",
         "--system-prompt", system, "--tools", "", "--allowedTools", ""] + (model.map { ["--model", $0] } ?? [])
    }

    public func complete(_ request: AIRequest) async throws -> String {
        guard let executable, isAvailable else { throw AIProviderFailure.notFound }
        let outcome = try await runCLI(executable, Self.arguments(system: request.system, model: request.claudeModel), Data(request.user.utf8), environment, request.timeout)
        return try Self.interpret(outcome)
    }

    /// Reads the single `result` object; `is_error`, a non-success subtype, a non-zero exit, empty or
    /// non-JSON output are failures.
    public static func interpret(_ o: CLIOutcome, now: Date = Date()) throws -> String {
        if o.timedOut { throw AIProviderFailure.timedOut }
        let trimmed = o.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            if let f = AIFailureText.classify(o.stderrText, now: now) { throw f }
            if o.status != 0 { throw AIProviderFailure.failed("exit \(o.status)") }
            throw AIProviderFailure.emptyOutput
        }
        let obj = ((try? JSONSerialization.jsonObject(with: Data(trimmed.utf8))) as? [String: Any])
            ?? trimmed.split(whereSeparator: \.isNewline).reversed().lazy
                .compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }.first
        guard let obj else {
            if let f = AIFailureText.classify(o.stdoutText + "\n" + o.stderrText, now: now) { throw f }
            throw AIProviderFailure.unreadable
        }
        let result = obj["result"] as? String ?? ""
        let isError = obj["is_error"] as? Bool ?? false
        let subtype = obj["subtype"] as? String ?? "success"
        if !isError, subtype == "success", o.status == 0, !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !AIFailureText.isBareNotice(result) {
            return result.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let status = (obj["api_error_status"] as? Int).map { " \($0)" } ?? ""
        if let f = AIFailureText.classify(result + "\n" + o.stderrText + status, now: now) { throw f }
        if isError || subtype != "success" { throw AIProviderFailure.failed(subtype == "success" ? "is_error" : subtype) }
        if o.status != 0 { throw AIProviderFailure.failed("exit \(o.status)") }
        throw AIProviderFailure.emptyOutput
    }
}

/// Runs one CLI and turns runner errors into provider failures.
private func runCLI(_ exe: URL, _ args: [String], _ stdin: Data, _ env: [String: String]?, _ timeout: TimeInterval) async throws -> CLIOutcome {
    do {
        return try await CLIRunner.run(executable: exe, arguments: args, stdin: stdin,
                                       environment: env ?? CLIRunner.childEnvironment(executable: exe), timeout: timeout)
    } catch let e as CLIRunnerError {
        throw e == .launchFailed ? AIProviderFailure.failed("launch") : AIProviderFailure.notFound
    }
}

// MARK: Anthropic API (only with a key)

/// The Messages API with the owner's own key (Keychain or ANTHROPIC_API_KEY), raw HTTP.
public struct AnthropicAPIProvider: AIProvider {
    public let id = AIProviderID.anthropicAPI
    public var key: String?
    public var transport: any AITransport

    public init(key: String?, transport: any AITransport = URLSessionAITransport()) {
        self.key = key
        self.transport = transport
    }

    public var isAvailable: Bool { key != nil && !AIReference.model.isEmpty }

    public func complete(_ request: AIRequest) async throws -> String {
        guard let key, !(request.apiModel ?? AIReference.model).isEmpty else { throw AIProviderFailure.notSetUp }
        let data = try JSONSerialization.data(withJSONObject: AIReference.body(system: request.system, user: request.user, maxTokens: request.maxTokens, model: request.apiModel))
        let headers = ["x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json"]
        let (resp, status): (Data, Int)
        do { (resp, status) = try await transport.send(data, headers: headers, to: AIReference.endpoint) } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw AIProviderFailure.offline
        }
        switch status {
        case 200: break
        case 401, 403: throw AIProviderFailure.notSignedIn
        case 429: throw AIProviderFailure.rateLimited(until: nil)
        default: throw AIProviderFailure.http(status)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: resp) as? [String: Any] else { throw AIProviderFailure.unreadable }
        if obj["stop_reason"] as? String == "refusal" { throw AIProviderFailure.declined }
        let text = (obj["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw AIProviderFailure.unreadable }
        return text
    }
}

// MARK: State on disk (cooldowns, log)

public enum AIState {
    /// MACDICT_COMMUNITY_AI_STATE_DIR, else ~/Library/Application Support/MacDict Community.
    public static var directory: URL {
        if let p = ProcessInfo.processInfo.environment["MACDICT_COMMUNITY_AI_STATE_DIR"], !p.isEmpty {
            return URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MacDict Community", isDirectory: true)
    }
}

/// "Resting until …" per provider, kept across relaunches (ai-cooldowns.json).
public final class AICooldownStore: @unchecked Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var until: Date
        public var reason: String
    }

    public let url: URL?
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    /// `url` nil: in memory only.
    public init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            entries = (try? dec.decode([String: Entry].self, from: data)) ?? [:]
        }
    }

    public static let shared = AICooldownStore(url: AIState.directory.appendingPathComponent("ai-cooldowns.json"))

    /// The cooldown still running for this provider, if any.
    public func entry(_ id: AIProviderID, now: Date = Date()) -> Entry? {
        lock.lock(); defer { lock.unlock() }
        guard let e = entries[id.rawValue], e.until > now else { return nil }
        return e
    }

    public func until(_ id: AIProviderID, now: Date = Date()) -> Date? { entry(id, now: now)?.until }

    public func set(_ id: AIProviderID, until: Date, reason: String) {
        lock.lock(); entries[id.rawValue] = Entry(until: until, reason: reason); let snapshot = entries; lock.unlock()
        save(snapshot)
    }

    public func clear(_ id: AIProviderID) {
        lock.lock()
        guard entries.removeValue(forKey: id.rawValue) != nil else { lock.unlock(); return }
        let snapshot = entries
        lock.unlock()
        save(snapshot)
    }

    private func save(_ snapshot: [String: Entry]) {
        guard let url else { return }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? enc.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// One line per provider attempt (provider, outcome, seconds, purpose): never the prompt or the answer.
public final class AIEventLog: @unchecked Sendable {
    public let url: URL?
    private let lock = NSLock()
    private static let logger = Logger(subsystem: "org.macdict.community", category: "ai")

    public init(url: URL?) { self.url = url }
    public static let shared = AIEventLog(url: AIState.directory.appendingPathComponent("ai.log"))

    public func record(_ provider: AIProviderID, outcome: String, seconds: TimeInterval, purpose: String, until: Date? = nil) {
        var line = "\(ISO8601DateFormatter().string(from: Date())) \(provider.rawValue) \(outcome) \(String(format: "%.1f", seconds))s purpose=\(purpose)"
        if let until { line += " cooldown-until=\(ISO8601DateFormatter().string(from: until))" }
        Self.logger.info("\(line, privacy: .public)")
        guard let url else { return }
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = Data((line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            _ = try? h.seekToEnd(); try? h.write(contentsOf: data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }

    /// Tests: the lines written so far.
    public func lines() -> [String] {
        guard let url, let s = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return s.split(separator: "\n").map(String.init)
    }
}

// MARK: Settings

/// Settings ▸ AI reference: provider order, on/off, and a path override per CLI.
public struct AIProviderSettings: Equatable, Sendable {
    public var order: [AIProviderID]
    public var disabled: Set<AIProviderID>
    public var paths: [AIProviderID: String]

    public static let defaultOrder: [AIProviderID] = [.codex, .claude, .anthropicAPI]
    public static let orderKey = "AIProviderOrder"
    public static let disabledKey = "AIProviderDisabled"
    public static func pathKey(_ id: AIProviderID) -> String { "AIProviderPath.\(id.rawValue)" }

    public init(order: [AIProviderID] = defaultOrder, disabled: Set<AIProviderID> = Set(AIProviderID.allCases), paths: [AIProviderID: String] = [:]) {
        // Every provider appears once; unknown or missing ones keep their default place at the end.
        var o: [AIProviderID] = []
        for id in order + Self.defaultOrder where !o.contains(id) { o.append(id) }
        self.order = o
        self.disabled = disabled
        self.paths = paths
    }

    public var enabledOrder: [AIProviderID] { order.filter { !disabled.contains($0) } }

    public static func load(_ d: UserDefaults = .standard) -> AIProviderSettings {
        let order = (d.stringArray(forKey: orderKey) ?? []).compactMap(AIProviderID.init(rawValue:))
        let disabled = Set((d.stringArray(forKey: disabledKey) ?? AIProviderID.allCases.map(\.rawValue)).compactMap(AIProviderID.init(rawValue:)))
        var paths: [AIProviderID: String] = [:]
        for id in AIProviderID.allCases { if let p = d.string(forKey: pathKey(id)), !p.isEmpty { paths[id] = p } }
        return AIProviderSettings(order: order, disabled: disabled, paths: paths)
    }

    public func save(_ d: UserDefaults = .standard) {
        d.set(order.map(\.rawValue), forKey: Self.orderKey)
        d.set(AIProviderID.allCases.filter(disabled.contains).map(\.rawValue), forKey: Self.disabledKey)
        for id in AIProviderID.allCases {
            if let p = paths[id], !p.isEmpty { d.set(p, forKey: Self.pathKey(id)) } else { d.removeObject(forKey: Self.pathKey(id)) }
        }
    }

    public func moved(_ id: AIProviderID, by delta: Int) -> AIProviderSettings {
        var s = self
        guard let i = s.order.firstIndex(of: id) else { return s }
        let j = max(0, min(s.order.count - 1, i + delta))
        s.order.remove(at: i); s.order.insert(id, at: j)
        return s
    }

    public func provider(_ id: AIProviderID, apiKey: String?) -> any AIProvider {
        switch id {
        case .codex: CodexCLIProvider(executable: AIBinaryLocator.locate("codex", override: paths[.codex]))
        case .claude: ClaudeCLIProvider(executable: AIBinaryLocator.locate("claude", override: paths[.claude]))
        case .anthropicAPI: AnthropicAPIProvider(key: apiKey)
        }
    }
}

// MARK: The chain

/// Why a provider was passed over for an answer.
public struct AISkip: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case resting(until: Date)
        case timedOut
        case notSignedIn
        case didNotAnswer
    }
    public var provider: AIProviderID
    public var reason: Reason

    /// "Codex at its limit until 2:26 AM", "Codex took too long", …
    public func phrase(now: Date = Date()) -> String {
        let name = provider.displayName
        switch reason {
        case .resting(let until): return "\(name) at its limit until \(AISkip.time(until, now: now))"
        case .timedOut: return "\(name) took too long"
        case .notSignedIn: return "\(name) not signed in"
        case .didNotAnswer: return "\(name) didn't answer"
        }
    }

    /// "2:26 AM" within a day, else "Nov 12, 2:26 AM".
    public static func time(_ d: Date, now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = d.timeIntervalSince(now) < 20 * 3600 ? "h:mm a" : "MMM d, h:mm a"
        return f.string(from: d)
    }
}

/// An answer and who gave it.
public struct AIAnswer: Equatable, Sendable {
    public var text: String
    public var provider: AIProviderID
    public var skipped: [AISkip]

    /// "answered by Claude · Codex at its limit until 2:26 AM" (missing providers aren't mentioned).
    public func attribution(now: Date = Date()) -> String {
        (["answered by \(provider.displayName)"] + skipped.map { $0.phrase(now: now) }).joined(separator: " · ")
    }
}

/// Tries each provider in order: skips those resting after a limit or not found, falls back on any failure,
/// puts a provider on cooldown when its message says when it can be asked again, and logs one prompt-free
/// line per attempt. Cancellation stops the chain (and kills a running CLI).
public struct AIProviderChain: Sendable {
    public var providers: [any AIProvider]
    public var cooldowns: AICooldownStore
    public var log: AIEventLog?
    /// Settings ▸ Test asks a resting provider anyway.
    public var respectCooldowns = true
    public var now: @Sendable () -> Date = { Date() }

    public init(providers: [any AIProvider], cooldowns: AICooldownStore = AICooldownStore(url: nil), log: AIEventLog? = nil) {
        self.providers = providers
        self.cooldowns = cooldowns
        self.log = log
    }

    /// The owner's chain from Settings (Codex → Claude → API with a key), with the shared cooldowns and log.
    public static func live(settings: AIProviderSettings = .load(), apiKey: String? = nil) -> AIProviderChain {
        AIProviderChain(providers: settings.enabledOrder.map { settings.provider($0, apiKey: $0 == .anthropicAPI ? (apiKey ?? AIKeyStore.key()) : nil) },
                        cooldowns: .shared, log: .shared)
    }

    public var hasUsableProvider: Bool { providers.contains { $0.isAvailable } }

    public func send(_ request: AIRequest, purpose: String = "reference", accept: (@Sendable (String) -> Bool)? = nil) async throws -> AIAnswer {
        var skipped: [AISkip] = []
        var failures: [(AIProviderID, AIProviderFailure)] = []
        for p in providers {
            try Task.checkCancellation()
            if respectCooldowns, let until = cooldowns.until(p.id, now: now()) {
                skipped.append(AISkip(provider: p.id, reason: .resting(until: until)))
                continue
            }
            guard p.isAvailable else { continue }
            let started = Date()
            do {
                let text = try await p.complete(request)
                if let accept, !accept(text) { throw AIProviderFailure.unreadable }
                try Task.checkCancellation()
                log?.record(p.id, outcome: "ok", seconds: Date().timeIntervalSince(started), purpose: purpose)
                cooldowns.clear(p.id)
                return AIAnswer(text: text, provider: p.id, skipped: skipped)
            } catch let f as AIProviderFailure {
                if Task.isCancelled {
                    log?.record(p.id, outcome: "cancelled", seconds: Date().timeIntervalSince(started), purpose: purpose)
                    throw CancellationError()
                }
                let until = f.cooldown(now: now())
                if let until { cooldowns.set(p.id, until: until, reason: f.logKind) }
                log?.record(p.id, outcome: f.logKind, seconds: Date().timeIntervalSince(started), purpose: purpose, until: until)
                failures.append((p.id, f))
                switch f {
                case .usageLimit, .rateLimited: skipped.append(AISkip(provider: p.id, reason: .resting(until: until ?? now())))
                case .timedOut: skipped.append(AISkip(provider: p.id, reason: .timedOut))
                case .notSignedIn: skipped.append(AISkip(provider: p.id, reason: .notSignedIn))
                case .notFound: break
                default: skipped.append(AISkip(provider: p.id, reason: .didNotAnswer))
                }
            } catch {
                log?.record(p.id, outcome: "cancelled", seconds: Date().timeIntervalSince(started), purpose: purpose)
                throw CancellationError()
            }
        }
        throw Self.summarize(failures: failures, skipped: skipped, now: now())
    }

    /// One provider tried: its own error (offline, http, …). Several, or only resting ones: one calm sentence.
    static func summarize(failures: [(AIProviderID, AIProviderFailure)], skipped: [AISkip], now: Date) -> AIError {
        if failures.isEmpty && skipped.isEmpty { return .notSetUp }
        if failures.count == 1, skipped.count <= 1, let (_, f) = failures.first {
            switch f {
            case .offline: return .offline
            case .http(let c): return .http(c)
            case .declined: return .declined
            case .unreadable: return .unreadable
            case .notSetUp, .notFound: return .notSetUp
            default: break
            }
        }
        let parts = skipped.map { $0.phrase(now: now) }
        return .unavailable(parts.isEmpty ? "No AI reference answered just now" : parts.joined(separator: " · "))
    }
}

// MARK: Settings ▸ status and Test

/// What Settings shows per provider: found, signed in, resting until …
public struct AIProviderStatus: Equatable, Sendable {
    public var id: AIProviderID
    /// The binary found (CLIs), nil when not found; the API has none.
    public var path: String?
    /// nil: not checked (yet) or not applicable.
    public var signedIn: Bool?
    public var restingUntil: Date?
    public var hasKey = false

    /// "found · signed in · resting until 2:26 AM", "not found (optional)", "key in Keychain"…
    public func summary(now: Date = Date()) -> String {
        var parts: [String] = []
        if id == .anthropicAPI {
            parts.append(hasKey ? "key set" : "no key (optional)")
        } else if path == nil {
            parts.append("not found (optional)")
        } else {
            parts.append("found")
            if let signedIn { parts.append(signedIn ? "signed in" : "not signed in") }
        }
        if let restingUntil { parts.append("resting until \(AISkip.time(restingUntil, now: now))") }
        return parts.joined(separator: " · ")
    }
}

public enum AIProviderCheck {
    /// The quick part: binary, key, cooldown (no process is started).
    public static func status(_ id: AIProviderID, settings: AIProviderSettings, hasKey: Bool,
                              cooldowns: AICooldownStore = .shared, now: Date = Date()) -> AIProviderStatus {
        let path = id.binaryName.flatMap { AIBinaryLocator.locate($0, override: settings.paths[id]) }?.path
        return AIProviderStatus(id: id, path: path, signedIn: nil, restingUntil: cooldowns.until(id, now: now), hasKey: hasKey)
    }

    /// Asks the CLI whether it is signed in (`codex login status`, `claude auth status`): no model call, no quota.
    public static func signedIn(_ id: AIProviderID, executable: URL) async -> Bool? {
        let args: [String]
        switch id {
        case .codex: args = ["login", "status"]
        case .claude: args = ["auth", "status"]
        case .anthropicAPI: return nil
        }
        guard let o = try? await CLIRunner.run(executable: executable, arguments: args, stdin: nil,
                                              environment: CLIRunner.childEnvironment(executable: executable), timeout: 10),
              !o.timedOut else { return nil }
        let text = (o.stdoutText + "\n" + o.stderrText).lowercased()
        switch id {
        case .claude:
            if let obj = (try? JSONSerialization.jsonObject(with: o.stdout)) as? [String: Any], let b = obj["loggedIn"] as? Bool { return b }
            return text.contains("not logged in") ? false : nil
        default:
            if text.contains("not logged in") || text.contains("not signed in") { return false }
            return o.status == 0 && text.contains("logged in") ? true : (o.status == 0 ? nil : false)
        }
    }

    /// Settings ▸ Test: one tiny prompt to that provider only (even if it is resting). "Claude answered in 3.2 s".
    public static func test(_ provider: any AIProvider, cooldowns: AICooldownStore = .shared, log: AIEventLog? = .shared) async -> String {
        guard provider.isAvailable else {
            return provider.id == .anthropicAPI ? "No key set, so nothing to test." : "\(provider.id.displayName) isn't installed here (optional)."
        }
        var chain = AIProviderChain(providers: [provider], cooldowns: cooldowns, log: log)
        chain.respectCooldowns = false
        let started = Date()
        do {
            let a = try await chain.send(AIRequest(system: "Reply with the single word OK.", user: "Say OK.", maxTokens: 16,
                                                   timeout: AIPurpose.test.timeout), purpose: "test")
            let secs = String(format: "%.1f", Date().timeIntervalSince(started))
            return "\(a.provider.displayName) answered in \(secs) s."
        } catch {
            if let until = cooldowns.until(provider.id) { return "\(provider.id.displayName) is at its limit until \(AISkip.time(until))." }
            return "\(provider.id.displayName): \(error)."
        }
    }
}
