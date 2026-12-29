import AppKit
import Foundation
import MacDictKit

/// "Your page" for the open word: notes, cards, Anki, related words, the AI reference box.
/// Every save is an explicit owner action (Save, Send to Anki, Keep as note); nothing here writes on its own.
@MainActor
final class PageModel: ObservableObject {
    enum Tab: Hashable { case notes, refined, selfTest }

    /// What the note editor is writing.
    struct NoteDraft: Equatable {
        var id: Int64 = 0
        var ref: SenseRef
        var kind: PageNote.Kind = .own
        var body = ""
        var sourceURL = ""
        var sourceTitle = ""
        /// The selected text the note was started from (shown above the editor as reference; not saved).
        var quote = ""
        /// A selection across senses: the same note is kept on each of these too ("Note on both").
        var extraRefs: [SenseRef] = []
    }

    struct CardDraft: Equatable {
        var id: Int64 = 0
        var ref: SenseRef
        var front: String
        var definition = ""
        var context = ""
        var source = ""
        var recognition = true
        var production = false
        var deck: String
        /// "Will I meet this again?" (Gwern's 5-minute rule): a light check before adding.
        var willMeetAgain = false
        /// The dictionary's own words for this sense, shown beside the editor (live, not saved).
        var reference: EntrySense?
    }

    enum AnkiState: Equatable {
        case idle
        case sending
        /// Anki closed (or AnkiConnect missing): n cards are waiting.
        case waiting(Int, ankiRunning: Bool)
        case sent(Int)
        /// Update in Anki rewrote n cards' notes.
        case updated(Int)
        case failed(String)
        /// A neutral word after an explicit send that had nothing to send ("Anki already has this text").
        case info(String)
    }

    enum AIState: Equatable {
        case notSetUp
        case ready
        case asking(String)
        case answered(question: String, answer: String)
        case error(String)
    }

    @Published var tab: Tab = .notes {
        didSet { if tab == .selfTest { ensureSelfTest() } }
    }
    /// Senses of the open entry marked studied (references + results; definitions are read live from the entry).
    @Published private(set) var studyMarks: [StudyMark] = []
    /// The Self-test run for the open entry.
    @Published private(set) var selfTest: SelfTestSession? {
        // Kept in memory per entry, so a lookup from inside the entry and Back resumes the run where it was.
        didSet { if let t = selfTest { keptRuns[t.entryKey] = t } }
    }
    /// Runs of entries opened this session (memory only; the results themselves are in the store).
    private var keptRuns: [String: SelfTestSession] = [:]
    /// "verb 1–14" typed in Self-test ▸ Mark a range.
    @Published var rangeText = ""
    /// "Ask AI for a harder one": only on that press.
    @Published private(set) var harder: HarderState = .idle

    enum HarderState: Equatable {
        case idle
        case asking
        case answered(String)
        case problem(String)
    }
    @Published private(set) var headword = ""
    @Published private(set) var dictionary: DictionaryID = .english
    /// The open entry's homonym number (bear¹ = 1); 0 when the headword has one entry in that dictionary.
    @Published private(set) var homonym = 0
    @Published private(set) var notes: [PageNote] = []
    @Published private(set) var cards: [PageCard] = []
    @Published var noteDraft: NoteDraft?
    @Published var cardDraft: CardDraft?
    /// The card editor's "The dictionary says" box: nil follows the window (open when wide, folded when narrow);
    /// the owner's click sets it for the card being written.
    @Published var cardReferenceOpen: Bool?
    @Published var cardRefinedOpen = false
    /// Refined tab: which examples' "Translation choice" boxes are open (key from RefinedView.choiceKey); view state only.
    @Published var refinedChoicesOpen: Set<String> = []
    @Published private(set) var senses: [EntrySense] = []
    @Published private(set) var pronunciation = ""
    @Published private(set) var related: RelatedWords?
    @Published private(set) var relatedNote = ""
    @Published var refined: RefinedEntry?
    @Published private(set) var anki: AnkiState = .idle
    @Published var ai: AIState = .notSetUp
    @Published var aiQuestion = ""
    @Published var storeError: String?
    /// No network (ReaderModel mirrors it): the AI box and difficulty estimates wait.
    @Published var isOffline = false

    // M4 · long entries
    /// The entry's phrase blocks ("Phrasal verbs", 24), for the outline.
    @Published private(set) var phraseBlocks: [(title: String, count: Int)] = []
    /// Senses of the whole host entry while a phrase is focused ("18 senses above").
    @Published private(set) var hostSenseCount = 0
    /// The sense at the top of the entry view (its anchor), for "verb · sense 14 of 28".
    @Published private(set) var topSenseAnchor: String?

    // M4 · difficulty dots (AI estimate)
    private(set) var difficultyItems: [DifficultyItem] = []
    @Published private(set) var difficulty: DifficultyEstimate?
    @Published private(set) var difficultyLoading = false
    /// The cached estimate was made for different senses (the dictionary was updated): hidden until refreshed.
    @Published private(set) var difficultyStale = false
    @Published private(set) var difficultyProblem: String?
    /// Settings ▸ Show difficulty dots, and Hide in the legend.
    @Published var showDifficulty: Bool = PageModel.showDifficultyDefault {
        didSet {
            guard showDifficulty != oldValue else { return }
            if persistsPrefs { UserDefaults.standard.set(showDifficulty, forKey: Prefs.showDifficulty) }
            if showDifficulty { difficultyFingerprint = ""; ensureDifficulty() }
        }
    }
    /// Off for snapshots and tests: they never change the owner's settings.
    var persistsPrefs = true
    private var difficultyToken = 0
    private var difficultyFingerprint = ""

    // M4 · cards for a selection across senses: one card per sense, written one after another.
    @Published private(set) var cardQueue: [EntrySense] = []
    @Published private(set) var cardQueueTotal = 0

    let store: PageStore?
    /// The Anki settings in use. Re-read from anki.json before each send (Settings and hand edits apply at once),
    /// unless a fixed config was given (tests, snapshots).
    private(set) var ankiConfig: AnkiConfig
    private let fixedAnkiConfig: Bool
    /// A fixed AnkiConnect client (tests, snapshots); otherwise one is made from the config's endpoint.
    private let ankiClientOverride: AnkiConnect?
    var ankiClient: AnkiConnect {
        ankiClientOverride ?? AnkiConnect(endpoint: URL(string: ankiConfig.endpoint) ?? URL(string: "http://127.0.0.1:8765")!)
    }
    var aiReference: AIReference
    /// Built from Settings ▸ AI reference (rebuilt when those change), unless a fixed one was given (tests, snapshots).
    private let fixedAI: Bool
    private var aiSettings = AIProviderSettings.load()
    /// Difficulty dots and related-word ordering: one at a time, cached per entry and version.
    let aiQueue: AIBackgroundQueue
    /// "answered by Claude · Codex at its limit until 2:26 AM" under the AI reference box's answer.
    @Published private(set) var aiAttribution: String?
    /// The same for the harder question.
    @Published private(set) var harderAttribution: String?
    /// Running AI work, cancelled (and its CLI killed) when the owner moves to another word.
    private var askTask: Task<Void, Never>?
    private var harderTask: Task<Void, Never>?
    private var difficultyTask: Task<Void, Never>?
    private var relatedAITask: Task<Void, Never>?
    var refinedLibrary: RefinedLibrary
    private let fixedRefinedLibrary: Bool
    /// Cards a send is handling right now: a second Send, Try now or the retry timer skips them.
    private var inFlight: Set<Int64> = []
    private var retrying = false
    /// Off by default: AI ordering of Related words sends headwords only, and only when the key is set up.
    var orderRelatedWithAI = true
    var engine: LookupEngine?

    // A · auto-rewrite on search
    /// The open word's rewrite state (queued, running, waiting to retry …); nil when nothing is going on for it.
    @Published var rewriteStatus: RewriteStatus?
    var rewriteCoordinator: RewriteCoordinator?
    var rewriteStatuses: [String: RewriteStatus] = [:]
    /// When each word's rewrite started running (the clock of "Rewriting… 1:42"), and the open word's copy of it.
    var rewriteRunStarts: [String: Date] = [:]
    @Published var rewriteStartedAt: Date?
    /// "Rewrite again" was pressed while the open word was being rewritten: one more rewrite follows.
    @Published var rewriteFollowUp = false
    var lastAutoRewriteSetting = PageModel.autoRewriteEnabled
    var rewriteOpenTask: Task<Void, Never>?
    /// How long an entry stays open before its rewrite is queued (never on every keystroke).
    var rewriteDelay: Duration = .milliseconds(1500)
    /// A refined file for this word was written (Compare refreshes its navigator).
    var onRefinedFileChanged: ((String) -> Void)?
    private var relatedCache: [String: RelatedWords] = [:]
    private var retryTask: Task<Void, Never>?
    private var loadToken = 0
    private var askToken = 0
    private var harderToken = 0

    init(store: PageStore?, storeProblem: String? = nil, ankiConfig: AnkiConfig? = nil, ankiClient: AnkiConnect? = nil,
         aiReference: AIReference? = nil, aiQueue: AIBackgroundQueue? = nil, refinedLibrary: RefinedLibrary? = nil) {
        self.store = store
        self.ankiConfig = ankiConfig ?? .load()
        self.fixedAnkiConfig = ankiConfig != nil
        self.ankiClientOverride = ankiClient
        self.aiReference = aiReference ?? .live()
        self.fixedAI = aiReference != nil
        self.aiQueue = aiQueue ?? (aiReference == nil ? .shared : AIBackgroundQueue())
        self.refinedLibrary = refinedLibrary ?? RefinedLibrary(folder: PageModel.refinedFolder)
        self.fixedRefinedLibrary = refinedLibrary != nil
        ai = self.aiReference.isSetUp ? .ready : .notSetUp
        if store == nil {
            storeError = "Your page can't be saved right now: \(storeProblem ?? "the page store didn't open"). Notes and cards are off until MacDict can open it."
        }
        if let store, let waiting = try? store.cards(status: .waiting), !waiting.isEmpty { scheduleRetry() }
        if !fixedRefinedLibrary {
            // Settings ▸ Refined entries folder: the open word's Refined tab follows at once.
            defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reloadRefinedFolderIfChanged(); self?.syncDifficultyPref(); self?.reloadAIIfChanged(); self?.autoRewriteSettingChanged() }
            }
        }
    }

    private var defaultsObserver: NSObjectProtocol?

    /// The page on disk. If it can't be opened, the page says so and Save stays off (nothing looks saved that isn't).
    static func withDefaultStore() -> PageModel {
        AnkiConfig.writeDefaultIfMissing()
        let page: PageModel
        do { page = PageModel(store: try PageStore(path: PageStore.defaultPath)) } catch {
            page = PageModel(store: nil, storeProblem: "\(error) (\(PageStore.defaultPath))")
        }
        page.installAutoRewrite()
        return page
    }

    /// Settings ▸ Anki deck and anki.json edits take effect at the next send, without a relaunch.
    func reloadAnkiConfig() {
        guard !fixedAnkiConfig else { return }
        ankiConfig = AnkiConfig.load()
    }

    /// Settings ▸ Refined entries folder takes effect on the next word opened (and at once for the open one).
    func reloadRefinedFolderIfChanged() {
        guard !fixedRefinedLibrary else { return }
        let folder = PageModel.refinedFolder
        guard folder?.standardizedFileURL != refinedLibrary.folder?.standardizedFileURL else { return }
        refinedLibrary = RefinedLibrary(folder: folder)
        refined = headword.isEmpty ? nil : refinedLibrary.entry(for: headword)
    }

    /// Settings ▸ AI reference (order, on/off, paths) changed: the next request uses the new chain.
    func reloadAIIfChanged() {
        guard !fixedAI else { return }
        let s = AIProviderSettings.load()
        guard s != aiSettings else { return }
        aiSettings = s
        aiReference = .live()
        switch ai {
        case .ready, .notSetUp: ai = aiReference.isSetUp ? .ready : .notSetUp
        default: break
        }
    }

    /// Settings ▸ Show difficulty dots changed while the window is open.
    func syncDifficultyPref() {
        guard persistsPrefs else { return }
        let v = PageModel.showDifficultyDefault
        if v != showDifficulty { showDifficulty = v }
    }

    /// Settings ▸ Refined entries folder (or MACDICT_COMMUNITY_REFINED_DIR).
    nonisolated static var refinedFolder: URL? {
        // Preference order: MACDICT_COMMUNITY_REFINED_DIR, then Settings, then the default; "~" expands in both.
        if let p = ProcessInfo.processInfo.environment["MACDICT_COMMUNITY_REFINED_DIR"], !p.isEmpty { return URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }
        if let p = UserDefaults.standard.string(forKey: Prefs.refinedFolder), !p.isEmpty { return URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }
        // Nothing set: the local refined folder, once it exists.
        let fallback = RefinedLibrary.defaultFolder
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    /// Snapshots and tests: read refined entries from another folder (nil = none set).
    func useRefinedLibrary(_ library: RefinedLibrary) {
        refinedLibrary = library
        refined = headword.isEmpty ? nil : library.entry(for: headword)
    }

    /// Why the open word has no refined entry (the Refined tab's quiet state).
    var refinedAbsence: RefinedLibrary.Absence { refinedLibrary.absence }

    // MARK: Opening a word

    func open(headword: String, dictionary: DictionaryID, homonym: Int = 0, engine: LookupEngine) {
        let changed = headword != self.headword
        let otherEntry = changed || dictionary != self.dictionary || homonym != self.homonym
        self.engine = engine
        self.dictionary = dictionary
        self.homonym = homonym
        // Another entry (dictionary or homonym) of the same word: its senses arrive when it loads; never
        // let the previous entry's senses stand in for it meanwhile.
        if otherEntry {
            senses = []; pronunciation = ""; reloadStudy(); selfTest = nil; harder = .idle
            phraseBlocks = []; hostSenseCount = 0; topSenseAnchor = nil; topBlockIndex = nil
            difficultyItems = []
            difficulty = nil; difficultyStale = false; difficultyProblem = nil; difficultyLoading = false; difficultyToken += 1
            difficultyFingerprint = ""
            cardQueue = []; cardQueueTotal = 0
            // Background AI work for the previous entry stops (a running CLI is killed).
            difficultyTask?.cancel(); difficultyTask = nil
            harderTask?.cancel(); harderTask = nil; harderAttribution = nil
        }
        reloadRefinedFolderIfChanged()
        guard changed else {
            // Same word again (e.g. after a sync): re-read its refined entry, which may have arrived meanwhile.
            if !headword.isEmpty { let fresh = refinedLibrary.entry(for: headword); if fresh != refined { refined = fresh } }
            return
        }
        self.headword = headword
        noteDraft = nil
        cardDraft = nil
        // An answer still on its way belongs to the previous word: drop it (ask() checks the token too).
        askToken += 1
        askTask?.cancel(); askTask = nil
        relatedAITask?.cancel(); relatedAITask = nil
        aiAttribution = nil
        switch ai {
        case .answered, .error, .asking: ai = aiReference.isSetUp ? .ready : .notSetUp
        default: break
        }
        reload()
        // The Refined tab stays where it is: a word not refined yet shows a quiet "not refined yet".
        refined = refinedLibrary.entry(for: headword)
        refinedChoicesOpen = []
        loadRelated()
        scheduleAutoRewrite()
    }

    func clear() {
        rewriteOpenTask?.cancel(); rewriteOpenTask = nil; rewriteStatus = nil; rewriteStartedAt = nil; rewriteFollowUp = false
        headword = ""; notes = []; cards = []; related = nil; refined = nil; noteDraft = nil; cardDraft = nil; senses = []
        studyMarks = []; selfTest = nil; harder = .idle
        difficultyItems = []; difficultyFingerprint = ""; difficultyToken += 1
        difficultyTask?.cancel(); difficultyTask = nil; difficultyLoading = false
    }

    func reload() {
        guard let store, !headword.isEmpty else { notes = []; cards = []; return }
        do {
            notes = try store.notes(for: headword)
            cards = try store.cards(for: headword)
            studyMarks = try store.studyMarks(dictionary: dictionary, headword: headword, homonym: homonym)
            storeError = nil
        } catch {
            storeError = "Your page couldn't be read (\(error))."
        }
    }

    func entrySenses(_ list: [EntrySense], pronunciation: String) {
        entrySenses(EntrySenseReport(senses: list, pronunciation: pronunciation, hostSenseCount: list.count))
    }

    func entrySenses(_ report: EntrySenseReport) {
        difficultyItems = dictionary == .english ? report.difficultyItems : []
        senses = report.senses
        pronunciation = report.pronunciation
        phraseBlocks = report.blocks
        hostSenseCount = report.hostSenseCount
        ensureSelfTest()
        ensureDifficulty()
    }

    /// The sense at the top of the view, or (pos < 0) the phrase block -pos-1 when the view is inside one.
    func topSense(pos: Int, number: Int) {
        let a: String? = pos > 0 ? SenseRef.anchor(pos: pos, sense: number) : nil
        let b: Int? = pos < 0 ? -pos - 1 : nil
        if a != topSenseAnchor { topSenseAnchor = a }
        if b != topBlockIndex { topBlockIndex = b }
    }

    /// The phrase block at the top of the view (whole entry scrolled to its phrases), if any.
    @Published private(set) var topBlockIndex: Int?

    /// The outline row for block `i` is the one being read (rows merge blocks of one title).
    func isCurrentBlock(_ i: Int) -> Bool {
        guard let b = topBlockIndex, b < phraseBlocks.count, i < phraseBlocks.count else { return false }
        return phraseBlocks[b].title == phraseBlocks[i].title
    }

    // MARK: Long entries (outline · sense N of M · progress)

    var isLongEntry: Bool { EntryOutline.isLong(senseCount: senses.count) }

    var outline: EntryOutline { EntryOutline(sections: rangeSections, blocks: phraseBlocks) }

    var topSense: EntrySense? { topSenseAnchor.flatMap { sense(forAnchor: $0) } }

    /// "verb · sense 14 of 28".
    var markerText: String? {
        if let b = topBlockIndex, b < phraseBlocks.count { return phraseBlocks[b].title.lowercased() }
        guard let s = topSense ?? senses.first, let section = rangeSections.first(where: { $0.pos == s.pos }) else { return nil }
        // Sub-senses (하다 1①, 1②…) count one by one, so "sense N of M" counts what the outline and progress count.
        let count = section.senses.count
        let n = section.senses.sorted().firstIndex(of: s.number).map { $0 + 1 } ?? s.number
        return EntryOutline.marker(sectionName: section.name, number: n, printed: section.byMajor ? "" : s.printed, of: count)
    }

    /// The outline row of the section being read.
    var currentSectionPos: Int? { topBlockIndex != nil ? nil : (topSense ?? senses.first)?.pos }

    /// "Mark verb 1–14 studied" for the sense at the top of the view.
    var upToRange: StudyRange? {
        guard let s = topSense, let section = rangeSections.first(where: { $0.pos == s.pos }) else { return nil }
        let marked = Set(liveStudyMarks.compactMap { m in m.ref.parts.flatMap { $0.pos == s.pos ? $0.sense : nil } })
        return StudyRange.upTo(current: s.number, in: section, marked: marked)
    }

    @discardableResult
    func markUpToCurrent() -> String? {
        guard let r = upToRange else { return nil }
        let list = senses.filter { $0.pos == r.pos && $0.number >= r.from && $0.number <= r.to }
        guard !list.isEmpty else { return nil }
        return markStudied(list, rangeLabel: r.label)
    }

    /// Where to pick up in a long entry: the first unmarked sense after the last marked one.
    var resumeSense: EntrySense? {
        let marked = Set(liveStudyMarks.map(\.ref.anchor))
        return EntryOutline.resumeAnchor(order: senses.map(\.anchor), marked: marked).flatMap { sense(forAnchor: $0) }
    }

    var studiedCount: Int { liveStudyMarks.filter { m in senses.contains { $0.anchor == m.ref.anchor } }.count }

    /// Mark a range's placeholder: the next senses not marked yet.
    var rangeSuggestion: String {
        StudyRange.suggestion(sections: rangeSections, marked: Set(liveStudyMarks.map(\.ref.anchor)))
    }

    // MARK: Difficulty dots (AI estimate; only with a key; cached per entry; stale ones hidden)

    static var showDifficultyDefault: Bool {
        UserDefaults.standard.object(forKey: Prefs.showDifficulty) == nil ? true : UserDefaults.standard.bool(forKey: Prefs.showDifficulty)
    }

    var entryFingerprint: String {
        DifficultyEstimator.fingerprint(senses: senses.map { ($0.anchor, $0.definition) }, items: difficultyItems)
    }

    /// Dots are on the entry now (labelled in the rail's legend).
    /// Without an API key there are no dots at all, not even cached ones (absent quietly).
    var difficultyShown: Bool { aiReference.isSetUp && showDifficulty && !difficultyStale && !(difficulty?.levels.isEmpty ?? true) }

    /// The "out of date" message: only when the dots are on and a key can refresh them.
    var difficultyStaleNotice: Bool { difficultyStale && showDifficulty && aiReference.isSetUp }

    /// The network is back: ask for the open entry's dots if they waited for it.
    func networkCameBack() {
        guard !difficultyLoading else { return }
        difficultyFingerprint = ""
        ensureDifficulty()
    }

    /// Reuse legacy main-sense estimates and request only missing items, even after interrupted batches.
    func ensureDifficulty(force: Bool = false) {
        guard !senses.isEmpty || !difficultyItems.isEmpty, !headword.isEmpty else { return }
        let fp = entryFingerprint
        guard force || fp != difficultyFingerprint else { return }
        difficultyFingerprint = fp
        difficultyToken += 1
        difficultyTask?.cancel()
        difficultyLoading = false
        difficultyProblem = nil
        difficultyStale = false
        var existing: [String: Int] = [:]
        if !force, let cached = try? store?.difficulty(dictionary: dictionary, headword: headword, homonym: homonym) {
            difficulty = cached
            let legacy = difficultyItems.isEmpty ? fp : DifficultyEstimator.fingerprint(senses: senses.map { ($0.anchor, $0.definition) })
            guard let levels = cached.reusableLevels(currentFingerprint: fp, legacyFingerprint: legacy) else {
                difficultyStale = true
                return
            }
            existing = levels
        } else {
            difficulty = nil
        }
        guard aiReference.isSetUp, showDifficulty, !isOffline else { return }
        requestDifficulty(fingerprint: fp, existing: existing, force: force)
    }

    /// Snapshot hook: read the cache again (after a test wrote one).
    func refreshFromCacheForSnapshot() {
        difficultyFingerprint = ""
        ensureDifficulty()
    }

    /// Refresh (the stale message's button): asks again.
    func refreshDifficulty() {
        difficultyFingerprint = ""
        guard aiReference.isSetUp else { return }
        ensureDifficulty(force: true)
    }

    private func requestDifficulty(fingerprint fp: String, existing: [String: Int], force: Bool) {
        let token = difficultyToken, word = headword, dict = dictionary, hom = homonym, ref = aiReference, queue = aiQueue
        let sections = rangeSections.map { DifficultyEstimator.Section(pos: $0.pos, word: $0.name, senses: $0.senses) }
        let items = difficultyItems
        guard !DifficultyEstimator.batches(sections: sections, items: items, excluding: Set(existing.keys)).isEmpty else { return }
        difficultyLoading = true
        difficultyTask = Task {
            let save: @MainActor @Sendable ([String: Int]) -> Void = { levels in
                guard token == self.difficultyToken, self.difficulty?.levels != levels else { return }
                let e = DifficultyEstimate(levels: levels, fingerprint: fp)
                try? self.store?.saveDifficulty(e, dictionary: dict, headword: word, homonym: hom)
                self.difficulty = e
                self.difficultyStale = false
            }
            do {
                let levels = try await DifficultyEstimator.estimate(
                    word: word, dictionary: dict, homonym: hom, fingerprint: fp,
                    sections: sections, items: items, queue: queue, reference: ref,
                    existing: existing, force: force, isCurrent: { @MainActor in
                        token == self.difficultyToken && self.showDifficulty && !self.isOffline
                    }, checkpoint: save)
                save(levels) // Also handles a queue-cache hit without a provider call.
            } catch is CancellationError {
                // Moved on: nothing to say.
            } catch {
                guard token == self.difficultyToken else { return }
                // Quiet: the dots are a hint; the rest of the page never depends on them.
                self.difficultyProblem = "\(error)"
            }
            if token == self.difficultyToken { self.difficultyLoading = false }
        }
    }

    /// The level of one sense, if shown.
    func difficultyLevel(for s: EntrySense) -> DifficultyLevel? {
        guard difficultyShown, let n = difficulty?.levels[s.anchor] else { return nil }
        return DifficultyLevel(rawValue: n)
    }

    /// The ref points into the entry open now: same dictionary, same headword, same homonym.
    func isOpenEntry(_ ref: SenseRef) -> Bool {
        ref.isIn(dictionary: dictionary, headword: headword, homonym: homonym)
    }

    /// The open entry's sense a note or card points at, or nil when the ref belongs to another entry
    /// (another dictionary, homonym or word): p/s numbers only mean something inside their own entry.
    func sense(for ref: SenseRef) -> EntrySense? {
        guard isOpenEntry(ref), let p = ref.parts else { return nil }
        return senses.first { $0.pos == p.pos && $0.number == p.sense }
    }

    /// The sense a note or card points at reads differently now (a dictionary update renumbered or rewrote it).
    /// Only refs that carry a fingerprint can tell, and only while their own entry is open; older ones never warn.
    func senseChanged(_ ref: SenseRef) -> Bool {
        guard !ref.hint.isEmpty, isOpenEntry(ref), !senses.isEmpty else { return false }
        guard let s = sense(for: ref) else { return true }
        return SenseRef.hint(forDefinition: s.definition) != ref.hint
    }

    /// The one label used everywhere (notes, cards, pickers): "N2", or "sense 2" when there is no part of speech.
    func senseLabel(_ ref: SenseRef) -> String {
        guard let p = ref.parts else { return "the whole entry" }
        return ref.tag.isEmpty ? "sense \(p.sense)" : ref.tag
    }

    /// "N2 · the quality of belonging to…" cut at a word boundary, with an ellipsis.
    static func senseTitle(_ s: EntrySense, maxLength: Int = 34) -> String {
        let lead = s.tag.isEmpty ? "sense \(s.number)" : s.tag
        return "\(lead) · \(shortGloss(s.definition, maxLength: maxLength))"
    }

    /// Cuts at the last space, comma or semicolon before `maxLength` (never inside a word or an open bracket).
    static func shortGloss(_ text: String, maxLength: Int) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > maxLength else { return t }
        var cut = String(t.prefix(maxLength))
        if let open = cut.lastIndex(where: { "([（〔".contains($0) }), !cut[open...].contains(where: { ")]）〕".contains($0) }) {
            cut = String(cut[..<open])
        }
        if let b = cut.lastIndex(where: { " ,;".contains($0) }), cut.distance(from: cut.startIndex, to: b) >= maxLength / 3 {
            cut = String(cut[..<b])
        }
        return cut.trimmingCharacters(in: CharacterSet(charactersIn: " ,;")) + "…"
    }

    private func ref(for sense: EntrySense?) -> SenseRef {
        SenseRef(dictionary: dictionary, headword: headword, anchor: sense?.anchor ?? "", tag: sense?.tag ?? "",
                 hint: sense.map { SenseRef.hint(forDefinition: $0.definition) } ?? "", homonym: homonym)
    }

    // MARK: Notes

    func startNote(from selection: EntrySelection?) {
        cardDraft = nil
        tab = .notes
        noteDraft = NoteDraft(ref: ref(for: selection?.sense), quote: String((selection?.text ?? "").prefix(300)))
    }

    /// "Note on both": one note, kept on each sense the selection touches.
    func startNote(from selection: EntrySelection, onSenses list: [EntrySense]) {
        guard let first = list.first else { startNote(from: selection); return }
        startNote(from: EntrySelection(text: selection.text, rect: .zero, sense: first))
        noteDraft?.extraRefs = list.dropFirst().map { ref(for: $0) }
    }

    /// "On N1 and N2".
    func noteTargets(_ d: NoteDraft) -> String {
        let labels = ([d.ref] + d.extraRefs).map(senseLabel)
        return labels.count <= 2 ? labels.joined(separator: " and ") : labels.dropLast().joined(separator: ", ") + " and " + labels.last!
    }

    func startClipping() {
        cardDraft = nil
        tab = .notes
        var d = NoteDraft(ref: ref(for: nil), kind: .clip)
        // A copied link is the usual start of a clipping.
        if let s = NSPasteboard.general.string(forType: .string), let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)),
           let scheme = u.scheme, scheme.hasPrefix("http") {
            d.sourceURL = u.absoluteString
        }
        noteDraft = d
    }

    func edit(_ note: PageNote) {
        cardDraft = nil
        noteDraft = NoteDraft(id: note.id, ref: note.ref, kind: note.kind, body: note.body, sourceURL: note.sourceURL, sourceTitle: note.sourceTitle)
    }

    func setNoteSense(_ sense: EntrySense?) {
        noteDraft?.ref = ref(for: sense)
    }

    var canSaveNote: Bool {
        guard store != nil, let d = noteDraft else { return false }
        let body = !d.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return d.kind == .own ? body : body && !d.sourceURL.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func saveNote() {
        guard let d = noteDraft, canSaveNote, let store else { return }
        var n = PageNote(id: d.id, ref: d.ref, kind: d.kind, body: d.body.trimmingCharacters(in: .whitespacesAndNewlines),
                         sourceURL: d.sourceURL.trimmingCharacters(in: .whitespaces), sourceTitle: d.sourceTitle.trimmingCharacters(in: .whitespaces))
        if n.ref.headword.isEmpty { n.ref.headword = headword }
        do {
            try store.save(n)
            // Note on both: the same words on each other sense the selection touched.
            if d.id == 0 {
                for r in d.extraRefs { var copy = n; copy.id = 0; copy.ref = r; try store.save(copy) }
            }
            noteDraft = nil; reload()
        } catch { storeError = "\(error)" }
    }

    func deleteNote(_ note: PageNote) {
        guard let store else { return }
        try? store.deleteNote(id: note.id)
        if noteDraft?.id == note.id { noteDraft = nil }
        reload()
    }

    // MARK: Cards

    func startCard(from selection: EntrySelection?) {
        reloadAnkiConfig()
        noteDraft = nil
        tab = .notes
        let sense = selection?.sense
        let r = ref(for: sense)
        cardReferenceOpen = nil
        cardRefinedOpen = false
        var d = CardDraft(ref: r, front: PageCard.defaultFront(for: r), deck: ankiConfig.deck, reference: sense)
        // Production (the effortful direction) starts as the owner last chose it.
        d.production = UserDefaults.standard.bool(forKey: Prefs.lastProduction)
        if let sel = selection, sel.inExample {
            // "Card with this example": the whole example sentence becomes the card's context.
            let ex = sel.example.trimmingCharacters(in: .whitespacesAndNewlines)
            d.context = String((ex.isEmpty ? sel.text.trimmingCharacters(in: .whitespacesAndNewlines) : ex).prefix(300))
            d.source = "\(dictionary.displayName) dictionary example"
            // The reference box beside the editor shows that example, not the sense's first one.
            if !ex.isEmpty { d.reference?.example = ex }
        }
        cardDraft = d
        cardQueue = []; cardQueueTotal = 0
    }

    /// "2 cards": a card for each sense the selection touches, one after another (one sense per card).
    func startCards(for list: [EntrySense], quote: String) {
        guard let first = list.first else { return }
        startCard(from: EntrySelection(text: quote, rect: .zero, sense: first))
        cardQueue = Array(list.dropFirst())
        cardQueueTotal = list.count
    }

    /// "Card 1 of 2 · next N2" while writing cards for a selection across senses.
    var cardQueueText: String? {
        guard cardQueueTotal > 1, cardDraft?.id == 0 else { return nil }
        let n = cardQueueTotal - cardQueue.count
        let next = cardQueue.first.map { " · next \($0.tag.isEmpty ? "sense \($0.printed)" : $0.tag)" } ?? ""
        return "Card \(n) of \(cardQueueTotal)\(next)"
    }

    func cancelCard() {
        cardDraft = nil
        cardQueue = []; cardQueueTotal = 0
    }

    private func startNextQueuedCard() {
        guard !cardQueue.isEmpty else { cardQueueTotal = 0; return }
        let next = cardQueue.removeFirst()
        let rest = cardQueue, total = cardQueueTotal
        startCard(from: EntrySelection(text: "", rect: .zero, sense: next))
        cardQueue = rest; cardQueueTotal = total
    }

    /// Compare ▸ Make a card: the editor on that Korean–English sense, prefilled only with the front and, if the owner picked one,
    /// a dictionary example (never text the rewrite wrote). The owner writes the rest.
    func startCard(sense: EntrySense?, example: String?, exampleFrom: DictionaryID?) {
        startCard(from: EntrySelection(text: "", rect: .zero, sense: sense))
        guard var d = cardDraft, let ex = example?.trimmingCharacters(in: .whitespacesAndNewlines), !ex.isEmpty else { return }
        d.context = String(ex.prefix(300))
        d.source = "\((exampleFrom ?? dictionary).displayName) dictionary example"
        d.reference?.example = ex
        cardDraft = d
    }

    /// Refined tab ▸ Card: the editor on the matching sense of the open entry (or the whole entry if none matches).
    func startCard(refinedPOS pos: String, number: Int) {
        let match = senses.first { englishPOS($0.posLabel).lowercased() == pos.lowercased() && $0.number == number }
            ?? (senses.contains { !englishPOS($0.posLabel).isEmpty } ? nil : senses.first { $0.number == number })
        startCard(from: EntrySelection(text: "", rect: .zero, sense: match))
    }

    func edit(_ card: PageCard) {
        noteDraft = nil
        cardReferenceOpen = nil
        cardRefinedOpen = false
        // "Will I meet this again?" is a prompt, never pre-answered.
        cardDraft = CardDraft(id: card.id, ref: card.ref, front: card.front, definition: card.definition, context: card.context, source: card.source,
                              recognition: card.recognition, production: card.production, deck: card.deck, willMeetAgain: false, reference: sense(for: card.ref))
    }

    /// Switching the sense in the editor updates the front's tag ("nobility (N1)" → "nobility (N2)") if the owner hasn't rewritten it.
    func setCardSense(_ sense: EntrySense?) {
        guard var d = cardDraft else { return }
        let oldDefault = PageCard.defaultFront(for: d.ref)
        d.ref = ref(for: sense)
        if d.front == oldDefault { d.front = PageCard.defaultFront(for: d.ref) }
        d.reference = sense
        cardDraft = d
    }

    var canSaveCard: Bool {
        guard store != nil, let d = cardDraft else { return false }
        return !d.front.trimmingCharacters(in: .whitespaces).isEmpty && !d.definition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (d.recognition || d.production)
    }

    @discardableResult
    func saveCard() -> PageCard? {
        guard let d = cardDraft, canSaveCard, let store else { return nil }
        var c = PageCard(id: d.id, ref: d.ref, front: d.front.trimmingCharacters(in: .whitespaces), definition: d.definition.trimmingCharacters(in: .whitespacesAndNewlines),
                         context: d.context.trimmingCharacters(in: .whitespacesAndNewlines), source: d.source.trimmingCharacters(in: .whitespacesAndNewlines),
                         recognition: d.recognition, production: d.production, deck: d.deck)
        if d.id != 0, let old = try? store.card(id: d.id) {
            c.recognitionNoteID = c.recognition ? old.recognitionNoteID : nil
            c.productionNoteID = c.production ? old.productionNoteID : nil
            c.sentAt = old.sentAt
            c.lastError = old.lastError
            // Ticking production on a card already in Anki leaves the new direction to send.
            c.status = c.isFullyInAnki ? .sent : (old.status == .sent ? .draft : old.status)
        }
        do {
            let saved = try store.save(c)
            if d.id == 0 { UserDefaults.standard.set(d.production, forKey: Prefs.lastProduction) }
            cardDraft = nil
            reload()
            if d.id == 0 { startNextQueuedCard() }
            return saved
        } catch {
            storeError = "\(error)"
            return nil
        }
    }

    func saveCardAndSend() {
        let oldDeck = cardDraft.flatMap { d in cards.first { $0.id == d.id }?.deck }
        guard let c = saveCard() else { return }
        // A card already in Anki whose text changed: the explicit send of the editor is an update of its notes
        // (plus any direction newly ticked).
        let edited = c.editedSinceSent, unsent = c.status != .sent
        if !edited && !unsent {
            // Said, not silent: the card is saved, and Anki already has its text (a Deck change moves nothing in Anki).
            anki = .info(oldDeck != nil && oldDeck != c.deck ? "Saved. Anki already has this text; the deck applies to notes sent from now on."
                                                                                       : "Saved. Anki already has this text, so nothing was sent.")
            return
        }
        guard !inFlight.contains(c.id), store != nil else { return }
        inFlight.insert(c.id)
        anki = .sending
        Task {
            if edited { await update([c]) }
            if unsent { await send([c], claimed: true) }
        }
    }

    /// The card being edited is already in Anki (at least one direction has its note).
    var draftIsInAnki: Bool {
        guard let d = cardDraft, d.id != 0, let c = cards.first(where: { $0.id == d.id }) else { return false }
        return c.recognitionNoteID != nil || c.productionNoteID != nil
    }

    /// Production is ticked but the word still shows in the context, so the front would give the answer away.
    var productionShowsWord: Bool {
        guard let d = cardDraft, d.production, !d.context.isEmpty else { return false }
        return !CardMapping.blanks(d.ref.headword.isEmpty ? headword : d.ref.headword, in: d.context)
    }

    func deleteCard(_ card: PageCard) {
        guard let store else { return }
        try? store.deleteCard(id: card.id)
        reload()
    }

    // MARK: Anki

    var unsentCards: [PageCard] { cards.filter { $0.status != .sent } }
    /// Cards in Anki whose text was edited since: Anki still has the earlier version.
    var editedCards: [PageCard] { cards.filter(\.editedSinceSent) }
    var sentCount: Int { cards.filter { $0.status == .sent }.count }
    func count(_ status: PageCard.Status) -> Int { cards.filter { $0.status == status }.count }
    /// A send is running for this card (its Send buttons are off).
    func isSending(_ card: PageCard) -> Bool { inFlight.contains(card.id) }

    var allWaitingCount: Int { (try? store?.cards(status: .waiting).count) ?? 0 }

    /// Part of speech and pronunciation for the back. Read from the open entry only when it is the card's own
    /// entry (dictionary + headword + homonym); otherwise (a retry while another word is open, another homonym)
    /// the part of speech comes from the card's own sense tag and the pronunciation is left out, never borrowed.
    func header(for card: PageCard) -> CardMapping.Header {
        let open = sense(for: card.ref).map { (partOfSpeech: englishPOS($0.posLabel), pronunciation: pronunciation) }
        return CardMapping.header(for: card, openEntry: open)
    }

    /// Korean–English labels its parts of speech in Korean; the owner's cards use English ("Noun").
    func englishPOS(_ label: String) -> String {
        let map = [("명사", "noun"), ("타동사", "verb"), ("자동사", "verb"), ("동사", "verb"), ("형용사", "adjective"), ("부사", "adverb"), ("전치사", "preposition")]
        for (k, v) in map where label.hasPrefix(k) { return v }
        return label.split(separator: " ").first.map(String.init) ?? label
    }

    /// Send to Anki (the page's button): this word's unsent cards.
    func sendUnsent() { startSend(unsentCards) }

    /// Marks the cards in flight before the first await, so a double click or a second button can't start another send.
    func startSend(_ list: [PageCard]) {
        let fresh = list.filter { !inFlight.contains($0.id) && $0.status != .sent }
        guard !fresh.isEmpty, store != nil else { return }
        inFlight.formUnion(fresh.map(\.id))
        anki = .sending
        Task { await send(fresh, claimed: true) }
    }

    /// Sends the cards one by one. Cards already being sent (by the retry timer or another button) are skipped;
    /// each result is recorded on the stored card's Anki columns only, so edits saved meanwhile are kept.
    func send(_ list: [PageCard], claimed: Bool = false) async {
        guard let store else { return }
        let mine = claimed ? list : list.filter { !inFlight.contains($0.id) }
        guard !mine.isEmpty else { return }
        if !claimed { inFlight.formUnion(mine.map(\.id)) }
        defer { inFlight.subtract(mine.map(\.id)) }
        anki = .sending
        reloadAnkiConfig()
        let sender = AnkiSender(client: ankiClient, config: ankiConfig)
        var sent = 0
        var lastError: String?
        var extras: [String] = []
        for card in mine {
            // The stored card, not the copy the button held: an edit saved since then is what goes to Anki.
            guard let current = (try? store.card(id: card.id)) ?? nil, !current.isFullyInAnki || current.status != .sent else { continue }
            let attempt = await sender.attempt(current, header: header(for: current))
            let recorded = (try? AnkiSender.record(attempt, on: current, in: store)) ?? nil
            // Notices recorded on the card: untracked notes in Anki, or a direction still to send.
            if let r = recorded, r.status == .sent || r.status == .draft, !r.lastError.isEmpty { extras.append(r.lastError) }
            switch recorded?.status {
            case .sent: sent += 1
            case .failed: if case .failed(let m) = attempt.outcome { lastError = m }
            default: break
            }
        }
        reload()
        let waiting = allWaitingCount
        if waiting > 0 {
            anki = .waiting(waiting, ankiRunning: Self.ankiIsRunning)
            scheduleRetry()
        } else if let lastError {
            anki = .failed(lastError)
        } else if !extras.isEmpty {
            // Sent, but Anki holds notes a card doesn't track (duplicates, or a direction now off), or a direction is
            // still to send: say so, never delete anything.
            anki = .info((sent > 0 ? "Sent to \(ankiConfig.deck). " : "") + extras.joined(separator: "\n"))
        } else {
            anki = .sent(sent)
        }
    }

    /// Update in Anki (explicit): rewrites the notes of cards edited since they were sent. Nothing is added.
    func updateEdited() { startUpdate(editedCards) }

    func startUpdate(_ list: [PageCard]) {
        let fresh = list.filter { !inFlight.contains($0.id) && $0.editedSinceSent }
        guard !fresh.isEmpty, store != nil else { return }
        inFlight.formUnion(fresh.map(\.id))
        anki = .sending
        Task { await update(fresh) }
    }

    private func update(_ list: [PageCard]) async {
        guard let store else { return }
        defer { inFlight.subtract(list.map(\.id)) }
        reloadAnkiConfig()
        let sender = AnkiSender(client: ankiClient, config: ankiConfig)
        var updated = 0
        var problem: String?
        for card in list {
            guard let current = (try? store.card(id: card.id)) ?? nil, current.editedSinceSent else { continue }
            let outcome = await sender.update(current, header: header(for: current))
            _ = try? AnkiSender.recordUpdate(outcome, on: current, in: store)
            switch outcome {
            case .sent: updated += 1
            case .waiting: problem = "Anki isn't reachable, so it still has the earlier version. Update again once Anki is open."
            case .failed(let m): problem = m
            }
        }
        reload()
        if let problem { anki = .failed(problem) } else { anki = .updated(updated) }
    }

    /// Cards the owner already sent while Anki was closed go out when it answers (checked every 30 s, only while some wait).
    func scheduleRetry() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled else { return }
                if await self.retryWaiting() { return }
            }
        }
    }

    /// True when nothing is left waiting.
    @discardableResult
    func retryWaiting() async -> Bool {
        guard let store else { return true }
        // One retry at a time; cards a manual send is handling are left to it.
        guard !retrying else { return false }
        retrying = true
        defer { retrying = false }
        reloadAnkiConfig()
        let sender = AnkiSender(client: ankiClient, config: ankiConfig)
        var headers: [Int64: CardMapping.Header] = [:]
        let waiting = ((try? store.cards(status: .waiting)) ?? []).filter { !inFlight.contains($0.id) }
        for c in waiting { headers[c.id] = header(for: c) }
        let fixed = headers
        let skip = inFlight
        inFlight.formUnion(waiting.map(\.id))
        let done = (try? await sender.flushWaiting(in: store, skip: skip, header: { @Sendable c in fixed[c.id] ?? .init() })) ?? []
        inFlight.subtract(waiting.map(\.id))
        reload()
        let left = allWaitingCount
        if left == 0 {
            let extras = done.filter { ($0.status == .sent || $0.status == .draft) && !$0.lastError.isEmpty }.map(\.lastError)
            if !extras.isEmpty { anki = .info(extras.joined(separator: "\n")) }
            else if !done.isEmpty { anki = .sent(done.filter { $0.status == .sent }.count) }
            return true
        }
        anki = .waiting(left, ankiRunning: Self.ankiIsRunning)
        return false
    }

    /// Anki's bundle id is net.ankiweb.anki (Anki 2.1.50+ and 25/26.x); older builds used net.ankiweb.dtop.
    static let ankiBundleIDs = ["net.ankiweb.anki", "net.ankiweb.dtop"]

    static var ankiIsRunning: Bool {
        if ankiBundleIDs.contains(where: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }) { return true }
        return NSWorkspace.shared.runningApplications.contains { $0.localizedName == "Anki" || $0.bundleURL?.lastPathComponent == "Anki.app" }
    }

    static var ankiAppURL: URL? {
        for id in ankiBundleIDs { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return u } }
        let fallback = URL(fileURLWithPath: "/Applications/Anki.app")
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    var canOpenAnki: Bool { Self.ankiAppURL != nil }

    func openAnki() {
        guard let url = Self.ankiAppURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// For snapshots and tests: show a given Anki state.
    func setAnkiState(_ s: AnkiState) { anki = s }

    // MARK: Related words

    private func loadRelated() {
        let word = headword
        loadToken += 1
        let token = loadToken
        if let cached = relatedCache[word] {
            related = cached; relatedNote = note(for: cached)
            // Not ordered yet (the owner moved on before): the queue's cache answers if it was ever ordered.
            if cached.ordering == .dictionary { relatedAITask = Task { await self.orderRelatedByAI(word: word, token: token) } }
            return
        }
        related = nil
        guard let engine else { return }
        Task {
            let r = await Task.detached(priority: .utility) { engine.relatedWords(for: word, records: engine.records(forHeadword: word)) }.value
            guard token == self.loadToken else { return }
            self.related = r
            self.relatedNote = self.note(for: r)
            self.relatedCache[word] = r
            self.relatedAITask = Task { await self.orderRelatedByAI(word: word, token: token) }
        }
    }

    private func note(for r: RelatedWords) -> String {
        switch r.ordering {
        case .ai: return "Ordered by AI reference"
        case .dictionary: return aiReference.isSetUp ? "From the dictionaries" : "From the dictionaries · AI ordering not set up"
        }
    }

    private func orderRelatedByAI(word: String, token: Int) async {
        guard orderRelatedWithAI, aiReference.isSetUp, let r = related, !r.isEmpty else { return }
        let ref = aiReference
        do {
            let groups = try await aiQueue.run(key: AIReference.relatedCacheKey(r), isCurrent: { @MainActor in token == self.loadToken }) {
                try await ref.relatedGroups(r)
            }
            let ordered = RelatedWordsFinder.applyAIOrder(r, json: groups)
            guard token == loadToken else { return }
            related = ordered
            relatedNote = note(for: ordered)
            relatedCache[word] = ordered
        } catch is CancellationError {
        } catch {
            guard token == loadToken else { return }
            relatedNote = "From the dictionaries · \(error)"
        }
    }

    /// The caption for a narrow panel: "AI-ordered" / "From dictionaries".
    var relatedNoteShort: String {
        if related?.ordering == .ai { return "AI-ordered" }
        return relatedNote.hasPrefix("From the dictionaries · AI ordering") ? "From dictionaries · no AI" : "From dictionaries"
    }

    /// Snapshot hook: show a given related-words result.
    func setRelated(_ r: RelatedWords) { related = r; relatedNote = note(for: r) }

    // MARK: Self-test (marked studied → covered → reveal → Got it / Not yet)

    /// "dict|headword|homonym" of the open entry.
    var entryKey: String { "\(dictionary.rawValue)|\(headword)|\(homonym)" }

    func reloadStudy() {
        guard let store, !headword.isEmpty else { studyMarks = []; return }
        studyMarks = (try? store.studyMarks(dictionary: dictionary, headword: headword, homonym: homonym)) ?? []
    }

    /// "noun 2" (Korean–English 명사 → noun; 자동사 → "intransitive verb" when the entry also has 타동사;
    /// Korean "noun ③"), or "sense 2" when the entry has no part of speech.
    func studyLabel(_ sense: EntrySense) -> String {
        let w = sectionWord(sense)
        return w.isEmpty ? "sense \(sense.printed)" : "\(w) \(sense.printed)"
    }

    /// The word that names a sense's part-of-speech section uniquely in this entry.
    func sectionWord(_ sense: EntrySense) -> String {
        rangeSections.first { $0.pos == sense.pos }?.name ?? StudyRange.englishPOS(sense.posLabel)
    }

    /// A mark whose sense the open entry no longer has, or whose definition reads differently now (a dictionary
    /// update renumbered or rewrote it). It is left out of covers, dots and the test, and shown neutrally.
    func markReadsDifferently(_ m: StudyMark) -> Bool {
        guard !senses.isEmpty else { return false }
        guard let s = sense(forAnchor: m.ref.anchor) else { return true }
        return !m.ref.hint.isEmpty && SenseRef.hint(forDefinition: s.definition) != m.ref.hint
    }

    /// Marks that still point at the sense they were made on (all of them until the entry's senses are known).
    var liveStudyMarks: [StudyMark] { studyMarks.filter { !markReadsDifferently($0) } }
    var staleStudyMarks: [StudyMark] { studyMarks.filter { markReadsDifferently($0) } }

    func studyMark(for sense: EntrySense) -> StudyMark? { studyMarks.first { $0.ref.anchor == sense.anchor } }

    /// The open entry's sense a mark points at (nil when the entry has no such sense now).
    func sense(forAnchor anchor: String) -> EntrySense? { senses.first { $0.anchor == anchor } }

    /// Marks senses studied (selection bar, a range). Returns the toast to show.
    @discardableResult
    func markStudied(_ list: [EntrySense], rangeLabel: String? = nil) -> String {
        guard let store else { return "Your page can't be saved right now, so nothing was marked." }
        let refs = list.map { ref(for: $0) }
        do {
            let added = try store.markStudied(refs)
            reloadStudy()
            ensureSelfTest()
            return SelfTestCopy.marked(labels: list.map(studyLabel), added: added, rangeLabel: rangeLabel)
        } catch {
            storeError = "\(error)"
            return "Couldn't mark that studied (\(error))."
        }
    }

    /// The entry's sections for a range: each part of speech with its sense numbers.
    var rangeSections: [StudyRange.Section] {
        var out: [StudyRange.Section] = []
        for s in senses {
            if let i = out.firstIndex(where: { $0.pos == s.pos }) { out[i].senses.append(s.number) }
            else { out.append(StudyRange.Section(pos: s.pos, label: s.posLabel, senses: [s.number])) }
        }
        return StudyRange.named(out)
    }

    /// The range typed in Mark a range, if the entry has it.
    var parsedRange: StudyRange? { StudyRange.parse(rangeText, sections: rangeSections) }

    /// "Mark verb 1–14 studied".
    @discardableResult
    func markRange() -> String? {
        guard let r = parsedRange else { return nil }
        let picks = r.select(in: rangeSections)
        let list = picks.compactMap { p in senses.first { $0.pos == p.pos && $0.number == p.sense } }
        guard !list.isEmpty else { return nil }
        let msg = markStudied(list, rangeLabel: r.label)
        rangeText = ""
        return msg
    }

    func unmark(_ mark: StudyMark) {
        guard let store else { return }
        try? store.unmarkStudied(id: mark.id)
        selfTest?.remove(anchor: mark.ref.anchor)
        reloadStudy()
        if selfTest?.items.isEmpty == true { keptRuns[entryKey] = nil; selfTest = nil }
    }

    /// Marks in sense order that the open entry has (a sense the dictionary no longer has is left out of the test).
    private var testableAnchors: [String] {
        liveStudyMarks.map(\.ref.anchor).filter { a in senses.contains { $0.anchor == a } }
    }

    /// Starts (or extends) the run when the Self-test tab is open and the entry's senses are known.
    func ensureSelfTest() {
        guard tab == .selfTest, !senses.isEmpty else { return }
        let anchors = testableAnchors
        if var t = selfTest, t.entryKey == entryKey {
            t.add(anchors: anchors)
            if t != selfTest { selfTest = t }
        } else if var t = keptRuns[entryKey], !anchors.isEmpty {
            t.keepOnly(marked: anchors)
            t.add(anchors: anchors)
            selfTest = t
            harder = .idle
        } else {
            selfTest = anchors.isEmpty ? nil : SelfTestSession(entryKey: entryKey, anchors: anchors)
            harder = .idle
        }
    }

    /// The sense being recalled now.
    var currentTestSense: EntrySense? {
        guard let a = selfTest?.currentItem?.anchor else { return nil }
        return sense(forAnchor: a)
    }

    func reveal() { selfTest?.reveal() }

    /// A cover in the entry was clicked.
    func revealFromEntry(pos: Int, number: Int) {
        guard tab == .selfTest else { return }
        selfTest?.reveal(anchor: SenseRef.anchor(pos: pos, sense: number))
    }

    /// Got it / Not yet: kept on the mark (the ring on its dot) and in its history.
    func answer(_ result: StudyResult) {
        guard var t = selfTest, let anchor = t.answer(result) else { return }
        selfTest = t
        harder = .idle
        if let store, let mark = studyMarks.first(where: { $0.ref.anchor == anchor }) {
            do { try store.recordResult(result, forMark: mark.id) } catch { storeError = "\(error)" }
        }
        reloadStudy()
    }

    func testAgain(onlyNotYet: Bool = false) {
        guard let t = selfTest else { return }
        selfTest = t.restarted(onlyNotYet: onlyNotYet, marked: testableAnchors)
        harder = .idle
    }

    /// What the entry draws: dots with rings for every studied sense; covers while Self-test is open.
    var studyOverlay: StudyOverlay {
        let testing = tab == .selfTest && !(selfTest?.items.isEmpty ?? true)
        let current = testing ? selfTest?.currentItem?.anchor : nil
        let marks: [StudyOverlay.Mark] = liveStudyMarks.compactMap { m in
            guard let p = m.ref.parts else { return nil }
            let inRun = selfTest?.items.contains { $0.anchor == m.ref.anchor } ?? false
            return StudyOverlay.Mark(pos: p.pos, n: p.sense, ring: m.ring.rawValue,
                                     cover: testing && inRun && (selfTest?.isCovered(m.ref.anchor) ?? false),
                                     current: current == m.ref.anchor)
        }
        var overlay = StudyOverlay(testing: testing, marks: marks)
        if difficultyShown, let e = difficulty {
            for s in senses {
                guard let n = e.levels[s.anchor], let level = DifficultyLevel(rawValue: n) else { continue }
                overlay.levels["\(s.pos).\(s.number)"] = level.cssColor
                overlay.levelNames["\(s.pos).\(s.number)"] = level.longLabel
            }
            for item in difficultyItems {
                guard let n = e.levels[item.anchor], let level = DifficultyLevel(rawValue: n) else { continue }
                overlay.levels[item.anchor] = level.cssColor
                overlay.levelNames[item.anchor] = level.longLabel
            }
        }
        return overlay
    }

    /// Covered definitions right now (the entry's caption says how many).
    var coveredCount: Int { studyOverlay.marks.filter(\.cover).count }

    /// "Ask AI for a harder one" (explicit): sends the word, its part of speech and the sense number only.
    func askHarder() {
        guard aiReference.isSetUp, let s = currentTestSense else { return }
        harder = .asking
        harderToken += 1
        let word = headword, token = harderToken, ref = aiReference
        let pos = StudyRange.englishPOS(s.posLabel), n = StudyRange.major(s.number)
        harderTask?.cancel()
        harderAttribution = nil
        harderTask = Task {
            AIPriorityGate.shared.begin(); defer { AIPriorityGate.shared.end() }
            do {
                let a = try await ref.harderAnswer(word: word, partOfSpeech: pos, sense: n)
                guard token == self.harderToken, word == self.headword, self.harder == .asking else { return }
                self.harder = .answered(a.text)
                self.harderAttribution = a.attribution()
            } catch is CancellationError {
            } catch {
                guard token == self.harderToken, word == self.headword, self.harder == .asking else { return }
                self.harder = .problem("\(error)")
            }
        }
    }

    func dismissHarder() { harder = .idle; harderAttribution = nil }

    /// Snapshot hook.
    func setHarder(_ h: HarderState, attribution: String? = nil) { harder = h; harderAttribution = attribution }

    // MARK: AI reference

    func ask(selection: String?) {
        let q = aiQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, aiReference.isSetUp else { return }
        ai = .asking(q)
        askToken += 1
        let word = headword, ref = aiReference, token = askToken
        askTask?.cancel()
        aiAttribution = nil
        askTask = Task {
            AIPriorityGate.shared.begin(); defer { AIPriorityGate.shared.end() }
            do {
                let a = try await ref.askAnswer(question: q, word: word, selection: selection)
                // The owner moved on to another word (or asked again): this answer isn't for the page shown now.
                guard token == self.askToken, word == self.headword else { return }
                self.ai = .answered(question: q, answer: a.text)
                self.aiAttribution = a.attribution()
                self.aiQuestion = ""
            } catch is CancellationError {
            } catch {
                guard token == self.askToken, word == self.headword else { return }
                self.ai = .error("\(error)")
            }
        }
    }

    /// The answer becomes a note only when the owner presses Keep as note (and can edit it first).
    func keepAnswerAsNote() {
        guard case .answered(let q, let a) = ai else { return }
        noteDraft = NoteDraft(ref: ref(for: nil), body: "AI reference — \(q)\n\(a)")
        ai = .ready
    }

    func dismissAnswer() { ai = aiReference.isSetUp ? .ready : .notSetUp; aiAttribution = nil }

    /// Snapshot hook: show an answer with its attribution line.
    func setAnswer(question: String, answer: String, attribution: String?) {
        ai = .answered(question: question, answer: answer); aiAttribution = attribution
    }
}
