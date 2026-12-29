import Foundation
import MacDictKit

// A · Auto-rewrite on search: the app side. The jobs run in `RewriteCoordinator` (MacDictKit); this wires it to the
// open word (after ~1.5 s), the Refined tab and Compare, and Settings ▸ Rewrite new words automatically.

extension PageModel {
    /// Settings ▸ Rewrite new words automatically (default off).
    nonisolated static var autoRewriteEnabled: Bool {
        UserDefaults.standard.object(forKey: Prefs.autoRewrite) as? Bool ?? false
    }

    /// Automatic rewriting is on (the queue's own setting; Settings ▸ Rewrite new words automatically for the real one).
    var autoRewriteOn: Bool { rewriteCoordinator?.config.enabled() ?? PageModel.autoRewriteEnabled }

    /// The real queue: the owner's providers, the configured rules, the refined folder, jobs kept in the AI state folder.
    func installAutoRewrite() {
        guard rewriteCoordinator == nil else { return }
        var config = RewriteConfig(
            refinedFolder: { PageModel.refinedFolder ?? RefinedLibrary.defaultFolder },
            rules: { RewriteRules.load() },
            chain: { AIProviderChain.live() },
            sources: { [weak self] word in await self?.rewriteSources(for: word) ?? RewriteSources(ke: [], noad: []) },
            enabled: { PageModel.autoRewriteEnabled },
            jobsFile: MacDictKit.AIState.directory.appendingPathComponent("rewrite-jobs.json"),
            onStatus: rewriteStatusSink())
        config.logFile = MacDictKit.AIState.directory.appendingPathComponent("rewrite.log")
        useRewriteCoordinator(RewriteCoordinator(config: config), resumeAfter: .seconds(4))
    }

    /// Where the queue reports to: always on the main thread, in order.
    func rewriteStatusSink() -> @Sendable (String, RewriteStatus?) -> Void {
        { [weak self] word, status in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.applyRewriteStatus(word, status) } }
        }
    }

    /// Snapshots and tests bring their own queue (fake CLIs, a temp folder).
    func useRewriteCoordinator(_ c: RewriteCoordinator?, resumeAfter: Duration? = nil) {
        rewriteCoordinator = c
        guard let c, let resumeAfter else { return }
        Task { try? await Task.sleep(for: resumeAfter); await c.resume() }
    }

    /// The Korean–English and NOAD entry text of a word, read here and handed to the provider; nothing is stored.
    func rewriteSources(for word: String) async -> RewriteSources {
        guard let engine = await MainActor.run(body: { self.engine }) else { return RewriteSources(ke: [], noad: []) }
        return await Task.detached(priority: .utility) {
            let outcome = engine.lookup(LookupRequest(query: word, exactOnly: true, dictionaries: [.koreanEnglish, .english]))
            func texts(_ d: DictionaryID) -> [String] {
                var seen = Set<String>(), out: [String] = []
                for item in outcome.groups.first(where: { $0.dictionary == d })?.items ?? [] {
                    let t = outcome.record(for: item).plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty, seen.insert(t).inserted { out.append(t) }
                    if out.count >= 6 { break }
                }
                return out
            }
            return RewriteSources(ke: texts(.koreanEnglish), noad: texts(.english))
        }.value
    }

    /// The entry has been open for a moment: queue its rewrite (once; the queue dedupes and checks the refined folder).
    func scheduleAutoRewrite() {
        rewriteOpenTask?.cancel(); rewriteOpenTask = nil
        let openKey = RewriteCoordinator.key(for: headword)
        rewriteStatus = openKey.flatMap { rewriteStatuses[$0] }
        rewriteStartedAt = openKey.flatMap { rewriteRunStarts[$0] }
        rewriteFollowUp = false
        guard let c = rewriteCoordinator, refined == nil, dictionary != .korean, !headword.isEmpty,
              RewriteCoordinator.key(for: headword) != nil else { return }
        let word = headword, delay = rewriteDelay
        rewriteOpenTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.headword == word, self.refined == nil else { return }
            await c.enqueue(word)
        }
    }

    /// "Rewrite again" (an auto entry), "Rewrite this word" (automatic rewriting is off) and "Try now" (waiting to retry).
    /// Pressed while the word is being rewritten, it queues exactly one follow-up instead of being lost.
    func rewriteNow() {
        guard let c = rewriteCoordinator, let key = RewriteCoordinator.key(for: headword) else { return }
        if case .running = rewriteStatuses[key] {
            // The running status stays; the follow-up is shown as a quiet line under it.
            rewriteFollowUp = true
        } else {
            rewriteStatus = .queued
            rewriteStatuses[key] = .queued
        }
        Task { [weak self] in
            _ = await c.enqueue(key, force: true)
            let pending = await c.followUpPending(key)
            await MainActor.run { self?.rewriteFollowUp = pending }
        }
    }

    func applyRewriteStatus(_ word: String, _ status: RewriteStatus?) {
        let wasRunning: Bool = { if case .running? = rewriteStatuses[word] { return true }; return false }()
        let isRunning: Bool = { if case .running? = status { return true }; return false }()
        rewriteStatuses[word] = status
        // The clock of "Rewriting… 1:42" starts when the work starts, not at each of its three steps.
        if isRunning { if !wasRunning { rewriteRunStarts[word] = Date() } } else { rewriteRunStarts[word] = nil }
        guard word == RewriteCoordinator.key(for: headword) else { return }
        rewriteStatus = status
        rewriteStartedAt = rewriteRunStarts[word]
        switch status {
        case .done, .skipped:
            rewriteFollowUp = false
            reloadRefinedFolderIfChanged()
            let fresh = refinedLibrary.entry(for: headword)
            if fresh != refined { refined = fresh; refinedChoicesOpen = [] }
            onRefinedFileChanged?(word)
        default: break
        }
    }

    /// Settings ▸ Rewrite new words automatically changed: waiting jobs show as paused, or go back in line.
    func autoRewriteSettingChanged() {
        let now = PageModel.autoRewriteEnabled
        guard now != lastAutoRewriteSetting else { return }
        lastAutoRewriteSetting = now
        guard let c = rewriteCoordinator else { return }
        Task { await c.refresh() }
    }

    /// What the Refined tab and Compare say about the open word's rewrite, or nil when there is nothing to say.
    var rewriteAvailable: Bool { rewriteCoordinator != nil }
}

extension RewriteStage {
    /// 0...1 for the progress bar.
    var progress: Double { 0.5 }
}

/// "Rewriting… (usually a few minutes)" and its quieter cousins.
enum RewriteCopy {
    static let working = "Rewriting… (usually a few minutes)"
    static let later = "Rewrite will try again later"
    static let paused = "Paused · automatic rewriting is off"
    static let followUp = "One more rewrite will start after this one."

    /// The moment between asking and starting (words are rewritten in parallel, each right away).
    static let queued = "Starting…"

    /// 0:07, 1:42, 12:03, 1:02:03.
    static func elapsed(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// The first line for a state, or nil when there is nothing to say.
    static func headline(_ s: RewriteStatus, now: Date = Date()) -> String? {
        switch s {
        case .queued: return queued
        case .running: return working
        case .paused: return paused
        case .retryLater, .needsRules: return later
        case .pilotFileBroken: return "This word's refined file can't be read"
        case .done, .skipped: return nil
        }
    }

    static func detail(_ s: RewriteStatus, now: Date = Date()) -> String {
        switch s {
        case .queued: return ""
        case .running(let st): return "\(st.label.prefix(1).uppercased())\(st.label.dropFirst())"
        case .paused: return "It continues when Rewrite new words automatically is back on in Settings, or you can rewrite this word now."
        case .retryLater(let at): return "Your providers are resting or offline. Next try \(AISkip.time(at, now: now))."
        case .needsRules: return "Check your custom rules folder or return to the built-in rules."
        case .done(let p): return "Written by \(p.displayName)."
        case .skipped: return ""
        case .pilotFileBroken: return "MacDict left the file exactly as it is. Repair or restore the local file to try again."
        }
    }
}
