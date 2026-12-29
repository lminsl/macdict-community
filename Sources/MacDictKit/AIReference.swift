import Foundation
import Security

/// Where the optional Anthropic API key comes from: the login Keychain (Settings ▸ AI reference),
/// else the ANTHROPIC_API_KEY environment variable. The key is never logged or shown.
public enum AIKeyStore {
    public static let service = "org.macdict.community.anthropic"
    public static let account = "api-key"

    public static func key(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        if let k = keychainKey(), !k.isEmpty { return k }
        if let k = environment["ANTHROPIC_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !k.isEmpty { return k }
        return nil
    }

    public static var isSetUp: Bool { key() != nil }

    static func keychainKey() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves (or, with an empty string, removes) the key in the login Keychain.
    @discardableResult
    public static func setKey(_ key: String) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(k.utf8)
        add[kSecAttrLabel as String] = "MacDict Community (Anthropic API key)"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

public protocol AITransport: Sendable {
    func send(_ body: Data, headers: [String: String], to url: URL) async throws -> (Data, Int)
}

public struct URLSessionAITransport: AITransport {
    public init() {}
    public func send(_ body: Data, headers: [String: String], to url: URL) async throws -> (Data, Int) {
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "POST"
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = body
        let (data, resp) = try await URLSession.shared.data(for: req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

public enum AIError: Error, Equatable, CustomStringConvertible {
    case notSetUp
    case offline
    case http(Int)
    case declined
    case unreadable
    /// No provider answered (limits, sign-in, timeouts): one calm sentence of who is resting until when.
    case unavailable(String)
    public var description: String {
        switch self {
        case .unavailable(let s): "\(s). Everything else works"
        case .notSetUp: "AI reference isn't set up"
        case .offline: "No connection, so no AI reference right now"
        case .http(let c): "The AI service answered \(c)"
        case .declined: "The AI declined to answer that"
        case .unreadable: "The AI's answer couldn't be read"
        }
    }
}

/// The small, optional AI reference. Every AI call goes through `send`, which tries the owner's providers in
/// order (Settings ▸ AI reference): the Codex CLI, then the Claude Code CLI (their own subscription logins), then
/// the Anthropic API when a key is set. It sends only the owner's question and the word or a short selection,
/// never the dictionary entry, and nothing it returns is saved unless the owner presses Keep as note.
public struct AIReference: Sendable {
    public static var model: String {
        (ProcessInfo.processInfo.environment["MACDICT_COMMUNITY_ANTHROPIC_MODEL"] ??
         UserDefaults.standard.string(forKey: "CommunityAnthropicModel") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    /// Selections longer than this are not sent (they would be dictionary text, which stays on this Mac).
    public static let maxSelection = 60

    public var chain: AIProviderChain

    /// The Anthropic API alone (tests, snapshots): never runs a CLI.
    public init(key: String? = AIKeyStore.key(), transport: any AITransport = URLSessionAITransport()) {
        chain = AIProviderChain(providers: [AnthropicAPIProvider(key: key, transport: transport)])
    }

    public init(chain: AIProviderChain) { self.chain = chain }

    /// The owner's chain from Settings.
    public static func live(defaults: UserDefaults = .standard) -> AIReference {
        AIReference(chain: .live(settings: .load(defaults)))
    }

    public var isSetUp: Bool { chain.hasUsableProvider }

    /// The request body (exposed for tests: it must never carry entry text).
    public static func body(system: String, user: String, maxTokens: Int = 2048, model: String? = nil) -> [String: Any] {
        [
            "model": model ?? Self.model,
            "max_tokens": maxTokens,
            "system": system,
            "messages": [["role": "user", "content": user]],
        ]
    }

    /// The one path every AI feature takes. `accept` rejects an answer that can't be used (the next provider is tried).
    public func answer(system: String, user: String, maxTokens: Int = 2048, purpose: AIPurpose = .reference,
                       accept: (@Sendable (String) -> Bool)? = nil) async throws -> AIAnswer {
        let req = AIRequest(system: system, user: user, maxTokens: maxTokens, timeout: purpose.timeout)
        return try await chain.send(req, purpose: "\(purpose)", accept: accept)
    }

    func send(system: String, user: String, maxTokens: Int = 2048, purpose: AIPurpose = .reference,
              accept: (@Sendable (String) -> Bool)? = nil) async throws -> String {
        try await answer(system: system, user: user, maxTokens: maxTokens, purpose: purpose, accept: accept).text
    }

    /// What the owner typed, about the word (and a short selection, if any).
    public static func askPrompt(question: String, word: String, selection: String?) -> String {
        var s = "Word: \(word)\n"
        if let sel = selection?.trimmingCharacters(in: .whitespacesAndNewlines), !sel.isEmpty, sel.count <= maxSelection, sel != word {
            s += "Selected: \(sel)\n"
        }
        return s + "Question: \(question)"
    }

    static let askSystem = """
    You are a brief reference for an advanced English learner whose first language is Korean, reading a dictionary entry. \
    Answer the question in at most 120 words, plainly, with at most two short examples. Do not write flashcards or definitions for them to copy.
    """

    public func ask(question: String, word: String, selection: String?) async throws -> String {
        try await askAnswer(question: question, word: word, selection: selection).text
    }

    /// The AI reference box: the answer and who gave it.
    public func askAnswer(question: String, word: String, selection: String?) async throws -> AIAnswer {
        try await answer(system: Self.askSystem, user: Self.askPrompt(question: question, word: word, selection: selection),
                         maxTokens: 2048, purpose: .reference)
    }

    /// Orders related-word candidates (and may add a few). Sends only headwords.
    public func orderRelated(_ r: RelatedWords) async throws -> RelatedWords {
        RelatedWordsFinder.applyAIOrder(r, json: try await relatedGroups(r))
    }

    /// The cache key of one related-words ordering: the headword and its candidates (a new candidate list asks again).
    public static func relatedCacheKey(_ r: RelatedWords) -> String {
        let words = [r.family, r.themed, r.confusable].map { $0.map(\.word).joined(separator: ",") }.joined(separator: "|")
        return "related|v1|\(r.headword)|\(DifficultyEstimator.fingerprint(senses: [("c", words)]))"
    }

    /// The AI's order as group → words (what the background queue caches).
    public func relatedGroups(_ r: RelatedWords) async throws -> [String: [String]] {
        let payload: [String: Any] = ["headword": r.headword, "family": r.family.map(\.word), "themed": r.themed.map(\.word), "confusable": r.confusable.map(\.word)]
        let user = String(data: try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]), encoding: .utf8) ?? "{}"
        let system = """
        You order related words for a learner studying an English word. Input: JSON with the headword and candidate words found in dictionaries. \
        Return only JSON {"family": [...], "themed": [...], "confusable": [...]}: family = the word family and derivatives, most useful first; \
        themed = words studied with it in a themed group; confusable = words easily confused with it. Keep every candidate word. \
        You may add up to 3 words to themed and 2 to confusable. Words only, no explanations.
        """
        let text = try await send(system: system, user: user, maxTokens: 2048, purpose: .background,
                                  accept: { Self.parseGroups($0) != nil })
        guard let json = Self.parseGroups(text) else { throw AIError.unreadable }
        return json
    }

    /// The first JSON object in the answer, as group → words.
    public static func parseGroups(_ text: String) -> [String: [String]]? {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b,
              let obj = try? JSONSerialization.jsonObject(with: Data(text[a...b].utf8)) as? [String: Any] else { return nil }
        var out: [String: [String]] = [:]
        for g in RelatedWords.Group.allCases { out[g.rawValue] = (obj[g.rawValue] as? [Any] ?? []).compactMap { $0 as? String } }
        return out
    }
}
