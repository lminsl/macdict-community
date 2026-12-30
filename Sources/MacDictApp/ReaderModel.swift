import AppKit
import Foundation
import MacDictKit

/// Text selected in the entry, with its rect in the web view's coordinates (points, top-left origin).
struct EntrySelection: Equatable {
    var text: String
    var rect: CGRect
    /// Bottom edge of the entry's headword block (headword + pronunciation), same coordinates.
    var headerBottom: CGFloat? = nil
    /// Bottom edge of the block (paragraph, sense) that holds the end of the selection.
    var blockBottom: CGFloat? = nil
    /// The sense the selection starts in (nil outside any numbered sense: headword, notes, origin).
    var sense: EntrySense? = nil
    /// The selection is inside an example sentence (the bar offers "Card with this example").
    var inExample = false
    /// That example sentence, whole (the card keeps it as context, even when only part of it was selected).
    var example = ""
    /// Every sense the selection touches, in entry order (Mark studied marks them all).
    var senses: [EntrySense] = []
}

/// One sense of the open entry as the page shows it (read live from the entry; never stored).
struct EntrySense: Equatable, Hashable {
    var pos: Int
    var posLabel: String
    var number: Int
    var definition: String
    var example: String
    /// The number as the entry prints it: "2", "③" (Korean, one tier), "1③" (Korean, under "1.").
    var printed: String

    init(pos: Int, posLabel: String, number: Int, definition: String, example: String = "", printed: String = "") {
        self.pos = pos; self.posLabel = posLabel; self.number = number; self.definition = definition; self.example = example
        self.printed = printed.isEmpty ? SenseRef.printedNumber(number) : printed
    }

    init?(json: [String: Any]) {
        guard let pos = json["pos"] as? Int, let n = json["n"] as? Int else { return nil }
        self.init(pos: pos, posLabel: json["label"] as? String ?? "", number: n,
                  definition: json["def"] as? String ?? "", example: json["ex"] as? String ?? "",
                  printed: json["printed"] as? String ?? "")
    }

    var anchor: String { SenseRef.anchor(pos: pos, sense: number) }
    var tag: String { SenseRef.tag(posLabel: posLabel, sense: number) }
}

/// A phrase opened inside its host entry ("give up" in give): the entry scrolls to the phrase's section and
/// frames it, the rest folded back; Your page (notes, cards, self-test) attaches to the phrase.
struct PhraseFocus: Equatable {
    /// What Your page calls it ("give up").
    var phrase: String
    var section: PhraseSection
    /// The host entry's headword and part of speech ("give", "verb").
    var host: String
    var hostPOS: String
    /// The entry record it belongs to (another record or dictionary drops the focus).
    var recordKey: String
    /// Show whole entry: the veil is lifted and Your page goes back to the host word.
    var expanded = false
    /// The longer phrase typed when a shorter section frames it ("make up for" → the "make up" section). Only the
    /// banner mentions it; Your page is the section's own.
    var typed: String? = nil
}

/// "결함 is already in your trail."
struct LoopPrompt: Equatable {
    var query: String
    var index: Int
    var preferredDictionary: DictionaryID?
}

/// State of the reading screen. All dictionary work happens in `LookupEngine` off the main thread.
@MainActor
final class ReaderModel: ObservableObject {
    @Published var searchText = ""
    @Published var onlineLookup: OnlineLookup?
    // Opt in only for the interactive app. Test and snapshot models stay local by default.
    var prefetchNaverEnabled = false {
        didSet { if !prefetchNaverEnabled { discardPreload() } }
    }
    private(set) var preloadedNaver: OnlineLookup?
    private var preloadWasOpened = false

    private func discardPreload() {
        // A visible page is now an explicit lookup. Leave it open until the user switches.
        if preloadedNaver !== onlineLookup { preloadedNaver?.close() }
        preloadedNaver = nil
        preloadWasOpened = false
    }

    private func prepareNaver(_ query: String, via: HistoryVia?) {
        // Once visible, the site may have navigated to another word, even via a hash change.
        // Keep browsing state across tabs, but start fresh on a new submission in that case.
        if preloadWasOpened || preloadedNaver?.query != query || preloadedNaver?.error != nil { discardPreload() }
        guard preloadedNaver == nil,
              OnlineDictionary.shouldPreloadNaver(query, via: via, enabled: prefetchNaverEnabled, offline: isOffline)
        else { return }
        preloadedNaver = OnlineLookup(.naver, query: query)
    }

    func showLocalDictionaries() {
        if onlineLookup !== preloadedNaver { onlineLookup?.close() }
        onlineLookup = nil
    }

    func selectOnlineDictionary(_ source: OnlineDictionary?) {
        guard let source else { showLocalDictionaries(); return }
        guard !isLoading, let query = outcome?.query, !query.isEmpty else { return }
        showLocalDictionaries()
        if source == .naver, let cached = preloadedNaver {
            if cached.query == query && cached.error == nil {
                preloadWasOpened = true
                onlineLookup = cached
                return
            }
            discardPreload()
        }
        onlineLookup = OnlineLookup(source, query: query)
    }
    @Published private(set) var outcome: LookupOutcome?
    @Published private(set) var selectedItemID: String?
    @Published private(set) var trail = LookupTrail()
    @Published var expandedGroups: Set<DictionaryID> = []
    @Published var startsWithExpanded = false
    @Published var selection: EntrySelection?
    /// Measured width of the selection bar (the entry pane clamps it inside the column).
    @Published var selectionBarWidth: CGFloat = 490
    @Published var loopPrompt: LoopPrompt?
    @Published var toast: String?
    @Published private(set) var isLoading = false
    @Published private(set) var noEntryStartsWith: [String]?
    /// Increments each time the entry web view finishes loading (snapshot sync).
    @Published private(set) var entryLoads = 0
    /// Bumped to ask the web view to clear its selection.
    @Published private(set) var clearSelectionToken = 0
    /// Words looked up from inside each entry, and web searches made from it ("Looked up from here").
    /// This session only, unless the owner turns on keeping it (Settings); then the pairs go to the page store.
    @Published private(set) var lookupLog = LookupLog()

    private(set) var engine: LookupEngine
    /// Bumped by Go ▸ Look Up (⌘L / ⌘F): the header focuses the search field and selects its text.
    @Published private(set) var focusSearchToken = 0
    /// Steps taken off by Back, newest last, with the entry that was open (Go ▸ Forward).
    private var forwardSteps: [(step: LookupTrail.Step, item: String?)] = []
    private var generation = 0
    /// Each recursive lookup takes a token; only the newest one may push (two quick Look ups → the last wins).
    private var recursiveToken = 0
    /// The entry open at each trail step (by step index), so Back and crumb jumps return to it.
    private var openItemByStep: [Int: String] = [:]
    private var toastTask: Task<Void, Never>?

    /// Your page (notes, cards, Anki, related words, AI reference) for the open word.
    let page: PageModel
    /// Compare mode: the review navigator, the open word's refined entry and the owner's feedback.
    let review: ReviewModel
    /// History: every word looked up across days (references only), and the panel that lists them.
    let history: HistoryModel

    init(engine: LookupEngine, page: PageModel? = nil) {
        self.engine = engine
        let p = page ?? PageModel.withDefaultStore()
        self.page = p
        self.review = ReviewModel(page: p)
        self.history = HistoryModel(page: p)
        history.onOpen = { [weak self] entry in self?.openFromHistory(entry) }
        loadKeptLookups()
        review.reader = self
        p.engine = engine
        p.onRefinedFileChanged = { [weak review] _ in review?.refinedFileChanged() }
    }

    /// Kept pairs come back when the owner keeps Looked up from here between launches.
    private func loadKeptLookups() {
        guard UserDefaults.standard.bool(forKey: Prefs.keepLookups), let kept = try? page.store?.allLookups() else { return }
        for pair in kept { lookupLog.note(LookupLog.Child(stored: pair.child), from: pair.parent) }
    }

    /// The word Your page attaches to: the dictionary form shown (went → go, 감사해요 → 감사하다).
    var pageHeadword: String {
        guard let outcome, let item = selectedItem else { return "" }
        if let f = phraseFocus, !f.expanded { return f.phrase }
        return outcome.banner(for: item)?.headword ?? item.headword
    }

    // MARK: Phrases (M4)

    @Published private(set) var phraseFocus: PhraseFocus?

    /// The phrase section the entry opens on, while it is focused.
    var activePhrase: PhraseFocus? { phraseFocus.flatMap { $0.expanded ? nil : $0 } }

    private func recordKey(_ item: ResultItem) -> String { "\(item.dictionary.rawValue)#\(item.recordIndex)" }

    /// Finds the phrase section for the open record (gave up → give up in give).
    private func computePhraseFocus() {
        guard let outcome, let item = selectedItem, let record = selectedRecord else { phraseFocus = nil; return }
        let key = recordKey(item)
        if let f = phraseFocus, f.recordKey == key { return }
        guard let phrase = PhraseFinder.phrase(query: outcome.query, resolution: outcome.banner(for: item), entryHeadword: record.entryHeadword),
              let section = PhraseFinder.find(phrase, html: record.html) else { phraseFocus = nil; return }
        // The page is named after the section, never after the spelling typed: "give something up", "gave up" and
        // "give up" all open the same section, so they share one Your page ("give up").
        // A shorter section found for a longer phrase ("make up" for "make up for") is that section's page too:
        // the typed phrase is not a headword, so it only shows in the banner.
        let name = section.lemma.isEmpty ? phrase.lowercased() : section.lemma
        let host = TextNormalization.displayHeadword(record.entryHeadword, dictionary: item.dictionary)
        let firstRow = outcome.allItems.first { $0.dictionary == item.dictionary && $0.recordIndex == item.recordIndex }
        let pos = StudyRange.englishPOS(firstRow?.partOfSpeech ?? item.partOfSpeech ?? "")
        var f = PhraseFocus(phrase: name, section: section, host: host, hostPOS: pos, recordKey: key)
        if section.isPartial, !section.lemma.isEmpty, PhraseFinder.normalize(phrase) != PhraseFinder.normalize(name) { f.typed = phrase.lowercased() }
        // Back to a step where the owner chose Show whole entry keeps the whole entry.
        if let i = currentStepIndex, wholeEntryByStep[i] == outcome.query { f.expanded = true }
        phraseFocus = f
    }

    /// Trail steps where Show whole entry was chosen (step index → the query then), so Back returns to it.
    private var wholeEntryByStep: [Int: String] = [:]
    private var currentStepIndex: Int? { trail.isEmpty ? nil : trail.steps.count - 1 }

    /// "Show whole entry": lift the veil; Your page goes back to the host word.
    func showWholeEntry() {
        guard var f = phraseFocus, !f.expanded else { return }
        f.expanded = true
        phraseFocus = f
        if let i = currentStepIndex, let q = outcome?.query { wholeEntryByStep[i] = q }
        clearSelection()
        syncPage()
    }

    /// Back to the phrase's own section after Show whole entry.
    func focusPhraseAgain() {
        guard var f = phraseFocus, f.expanded else { return }
        f.expanded = false
        phraseFocus = f
        if let i = currentStepIndex { wholeEntryByStep[i] = nil }
        clearSelection()
        syncPage()
    }

    // MARK: Status (M4)

    /// No network: web search and the AI wait; the dictionary, notes and self-test all work.
    @Published var isOffline = false {
        didSet {
            guard isOffline != oldValue else { return }
            if isOffline { discardPreload() }
            page.isOffline = isOffline
            // Back online: anything that waited for the network (difficulty dots for the open entry) runs now.
            if !isOffline { page.networkCameBack() }
            if !isOffline, let q = pendingWebSearch {
                pendingWebSearch = nil
                // Only while the owner is still on the word they searched from, and not long after: a browser tab
                // opening hours later on another word would be a surprise.
                let sameWord = pendingWebSearchFrom == trail.current?.query
                let recent = pendingWebSearchAt.map { Date().timeIntervalSince($0) < 15 * 60 } ?? false
                if sameWord, recent, let u = WebSearch.url(for: q) { NSWorkspace.shared.open(u) }
            }
        }
    }
    /// A web search asked for while offline; it opens when the network is back.
    @Published private(set) var pendingWebSearch: String?
    private var pendingWebSearchFrom: String?
    private var pendingWebSearchAt: Date?

    /// Dictionaries this lookup would read that are turned off on this Mac (Dictionary ▸ Settings).
    var dictionariesOff: [DictionaryID] {
        guard let outcome else { return [] }
        let wanted = outcome.request.dictionaries ?? (outcome.routing == .english ? engine.englishOrder : outcome.routing.defaultDictionaries)
        return wanted.filter { !engine.available.contains($0) }
    }

    /// Opens Dictionary.app, where Settings turns dictionaries on.
    func openDictionarySettings() {
        let url = URL(fileURLWithPath: "/System/Applications/Dictionary.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Entry commands (outline, resume)

    @Published private(set) var webCommand: WebCommand?
    private var commandID = 0

    func runInEntry(_ js: String) {
        commandID += 1
        webCommand = WebCommand(id: commandID, js: js)
    }

    func jumpToSection(pos: Int) {
        guard let first = page.senses.first(where: { $0.pos == pos }) else { return }
        jumpToSense(first)
    }

    func jumpToSense(_ s: EntrySense) {
        runInEntry("window.macdictJumpToSense && window.macdictJumpToSense(\(s.pos), \(s.number))")
    }

    func jumpToBlock(_ index: Int) {
        runInEntry("window.macdictScrollToBlock && window.macdictScrollToBlock(\(index))")
    }

    /// "Mark verb 1–14 studied" in a long entry: up to the sense being read.
    func markUpToCurrent() {
        if let msg = page.markUpToCurrent() { showToast(msg) }
    }

    /// The open entry's own homonym number (bear¹ = 1), read from the record itself so it is the same however
    /// the word was reached (bear, bears, a link); 0 when the entry carries none.
    var pageHomonym: Int {
        guard let r = selectedRecord else { return 0 }
        return EntryMetadata.homonymNumber(plainText: r.plainText, headword: r.entryHeadword) ?? 0
    }

    private func syncPage() {
        guard let outcome, !outcome.isEmpty, let item = selectedItem else { phraseFocus = nil; page.clear(); review.wordChanged(nil); return }
        computePhraseFocus()
        // Earlier builds kept a page under the typed phrase ("make up for"): it moves to the section's page once.
        var moved = 0
        if let f = activePhrase, let typed = f.typed, let store = page.store {
            moved = (try? store.movePhrasePage(from: typed, to: f.phrase, dictionary: item.dictionary)) ?? 0
        }
        page.open(headword: pageHeadword, dictionary: item.dictionary, homonym: activePhrase == nil ? pageHomonym : 0, engine: engine)
        if moved > 0 { page.reload(); page.reloadStudy() }
        review.wordChanged(pageHeadword)
    }

    // MARK: Compare mode (C)

    /// Compare toolbar button / View ▸ Compare Mode (⌘\). Opens on the word on screen, or the first word still to review.
    func toggleCompare() {
        review.compareOn.toggle()
        // The owner's own choice holds for the rest of the session: switched off, Korean–English words stop opening in Compare.
        compareIsDefault = false
        compareDeclined = !review.compareOn
        guard review.compareOn else { return }
        review.reloadRows()
        if outcome == nil || outcome?.isEmpty == true,
           let first = review.rows.first(where: { $0.status == .notReviewed }) ?? review.rows.first {
            review.open(first.word)
        }
    }

    /// Korean–English entries open in Compare (original | rewrite) unless the owner switched Compare off this session.
    /// Off in snapshots and tests unless a scenario asks for it; the app turns it on at launch.
    var compareByDefaultForKE = false
    /// Compare is on because of that default, not because the owner pressed it (so a non-KE word turns it back off).
    private(set) var compareIsDefault = false
    /// The owner switched Compare off this session: no more automatic Compare.
    private(set) var compareDeclined = false

    /// After a lookup lands: a Korean–English entry opens in Compare; leaving Korean–English undoes only the automatic Compare.
    private func applyCompareDefault() {
        guard compareByDefaultForKE else { return }
        let isKE = selectedItem?.dictionary == .koreanEnglish && activePhrase == nil
        if isKE {
            guard !review.compareOn, !compareDeclined else { return }
            review.compareOn = true
            compareIsDefault = true
            review.reloadRows()
        } else if review.compareOn && compareIsDefault {
            review.compareOn = false
            compareIsDefault = false
        }
    }

    /// Navigator row or j / k: the word opens through the normal lookup, as if typed.
    func openRefinedWord(_ word: String) {
        searchText = word
        submitSearch()
    }

    /// Compare's left column: the Korean–English entry of the word (the open one when it is Korean–English, else its first),
    /// or the homonym the owner picked there.
    var compareKEItem: ResultItem? {
        guard let outcome, let group = outcome.groups.first(where: { $0.dictionary == .koreanEnglish }) else { return nil }
        if let idx = review.leftRecordIndex, let it = group.items.first(where: { $0.recordIndex == idx }) { return it }
        if let s = selectedItem, s.dictionary == .koreanEnglish { return s }
        return group.items.first
    }

    /// The optional third column: the English dictionary's entry for the word.
    var compareNOADItem: ResultItem? {
        guard let outcome, let group = outcome.groups.first(where: { $0.dictionary == .english }) else { return nil }
        if let s = selectedItem, s.dictionary == .english { return s }
        return group.items.first
    }

    /// The Korean–English homonym number of the record on the left ("lie2" → 2), if it has one.
    var compareKEHomonym: Int? {
        guard let outcome, let item = compareKEItem else { return nil }
        let r = outcome.record(for: item)
        return item.homonymNumber ?? EntryMetadata.homonymNumber(plainText: r.plainText, headword: r.entryHeadword)
    }

    /// Shows the Korean–English homonym `h` on the left. False when there is no such homonym (or it is already showing).
    func switchCompareHomonym(to h: Int) -> Bool {
        guard let outcome, let cur = compareKEItem else { return false }
        for it in outcome.homonyms(of: cur) where it.recordIndex != cur.recordIndex {
            let r = outcome.record(for: it)
            if (it.homonymNumber ?? EntryMetadata.homonymNumber(plainText: r.plainText, headword: r.entryHeadword)) == h {
                review.leftRecordIndex = it.recordIndex
                return true
            }
        }
        return false
    }

    // MARK: Derived

    var selectedItem: ResultItem? {
        guard let outcome else { return nil }
        return outcome.allItems.first { $0.id == selectedItemID } ?? outcome.firstItem
    }

    var selectedRecord: DictionaryRecord? {
        guard let outcome, let item = selectedItem else { return nil }
        return outcome.record(for: item)
    }

    var banner: Resolution? {
        guard let outcome, let item = selectedItem else { return nil }
        return outcome.banner(for: item)
    }

    var homonyms: [ResultItem] {
        guard let outcome, let item = selectedItem else { return [] }
        return outcome.homonyms(of: item)
    }

    /// The headword the side panel and trail call the current entry.
    var currentWord: String { selectedItem?.headword ?? outcome?.query ?? "" }

    // MARK: Searching

    /// Typed search: starts a new trail.
    func submitSearch(via: HistoryVia? = .typed) {
        guard let q = TextNormalization.typedQuery(searchText) else {
            if TextNormalization.isTooLongForLookup(searchText) {
                showToast("That is too long to look up. Type a word or a short phrase.")
            } else if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                showToast("Nothing to look up there. Type a word in English or Korean.")
            }
            return
        }
        openItemByStep = [:]
        forwardSteps = []
        trail.start(q)
        Task { await load(trail.current!.request, via: via) }
    }

    /// A word from outside the window (macdict-community:// link, Services menu, Settings reopen): a new trail.
    /// `via` is how it arrived for History; nil (reopening the last word at launch) is not a lookup the owner made, so it is not kept.
    func lookUpExternal(_ raw: String, via: HistoryVia? = .url) {
        // Selected text from other apps often carries punctuation or quotes ("nobility.", “serendipity”).
        searchText = TextNormalization.lookupQuery(fromSelection: raw) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
        submitSearch(via: via)
    }

    // MARK: History

    /// A row of the History panel: opens the word in the dictionary and homonym it was looked up in.
    func openFromHistory(_ e: HistoryEntry) {
        // History works in Compare too: a Korean–English row stays in Compare; another dictionary's row goes back to reading.
        if review.compareOn && e.dictionary != .koreanEnglish { review.compareOn = false; compareIsDefault = false }
        searchText = e.headword
        openItemByStep = [:]
        forwardSteps = []
        trail.start(e.headword)
        Task {
            await load(trail.current!.request, preferredDictionary: e.dictionary, via: .history)
            if e.homonym > 0, let item = outcome?.allItems.first(where: { $0.dictionary == e.dictionary && $0.homonymNumber == e.homonym }),
               item.id != selectedItemID { select(item) }
            // Recorded here, after the clicked homonym is selected, so bear² counts bear² and not the default bear¹.
            if let item = selectedItem, !pageHeadword.isEmpty {
                history.record(dictionary: item.dictionary, headword: pageHeadword, homonym: activePhrase == nil ? pageHomonym : 0, via: .history)
            }
        }
    }

    /// Go ▸ History (⌘Y): the History dropdown under the top bar's History button, the same in every view.
    func toggleHistory() {
        history.toggle()
    }

    func focusSearch() { focusSearchToken += 1 }

    var canGoBack: Bool { trail.canGoBack }
    var canGoForward: Bool { !forwardSteps.isEmpty }

    /// Settings ▸ Dictionary order. Reloads the word on screen so the change shows at once.
    func setEnglishFirst(_ englishFirst: Bool) {
        let order: [DictionaryID] = englishFirst ? [.english, .koreanEnglish] : Routing.english.defaultDictionaries
        guard engine.englishOrder != order else { return }
        engine.englishOrder = order
        page.engine = engine
        if let step = trail.current, step.dictionaries == nil { Task { await load(step.request) } }
    }

    /// Same as `submitSearch` but awaitable (snapshot mode).
    func search(_ query: String) async {
        searchText = query
        openItemByStep = [:]
        forwardSteps = []
        trail.start(query)
        await load(trail.current!.request, via: .typed)
    }

    /// Recursive lookup from inside the entry (selection bar, cross-reference link, starts-with row).
    func lookUpFromEntry(_ raw: String, preferredDictionary: DictionaryID? = nil, via: HistoryVia = .lookUp) {
        Task { await lookUpFromEntryAsync(raw, preferredDictionary: preferredDictionary, via: via) }
    }

    func lookUpFromEntryAsync(_ raw: String, preferredDictionary: DictionaryID? = nil, via: HistoryVia = .lookUp) async {
        guard let q = TextNormalization.lookupQuery(fromSelection: raw) else {
            if TextNormalization.isTooLongForLookup(raw) {
                showToast("That selection is too long to look up. Select a word or a short phrase.")
            }
            return
        }
        // The entry we are reading picks the matching homonym of the next word (결점 → 하자 瑕疵).
        let context = selectedRecord.map { String($0.plainText.prefix(4000)) }
        let parent = lookupParent
        recursiveToken += 1
        let token = recursiveToken
        clearSelection()
        // A form of the entry being read (faults inside fault) lands on the same entry: say so
        // instead of adding a useless trail step. (A phrase lands on its own section, so it always opens.)
        var peeked: LookupOutcome?
        if let current = selectedRecord, !q.contains(" "), trail.current.map({ TextNormalization.foldedKey($0.query) != TextNormalization.foldedKey(q) }) ?? false {
            let engine = self.engine
            // A Back, crumb jump or typed search made while the peek runs wins over this lookup.
            let generationBefore = generation, trailBefore = trail
            let peek = await Task.detached(priority: .userInitiated) { engine.lookup(LookupRequest(query: q)) }.value
            guard token == recursiveToken, generation == generationBefore, trail == trailBefore else { return }
            peeked = peek
            // Compare in the dictionary being read (NOAD go vs went), not whichever dictionary comes first.
            let readingIn = preferredDictionary ?? selectedItem?.dictionary
            if let item = peek.defaultItem(in: readingIn, context: context), peek.record(for: item).plainText == current.plainText {
                showToast("“\(q)” leads to \(item.headword), the entry you are reading.")
                return
            }
        }
        switch trail.push(q) {
        case .pushed:
            forwardSteps = []
            if let parent { noteChild(q, of: parent) }
            loopPrompt = nil
            searchText = q
            let request = trail.current!.request
            await load(request, preferredDictionary: preferredDictionary, context: context,
                       precomputed: peeked?.request == request ? peeked : nil, via: via)
        case .alreadyCurrent:
            if let d = preferredDictionary { selectFirst(in: d) }
        case .loop(let index):
            loopPrompt = LoopPrompt(query: q, index: index, preferredDictionary: preferredDictionary)
        }
    }

    private func noteChild(_ word: String, of parent: String) {
        record(.word(word), from: parent)
    }

    private func record(_ child: LookupLog.Child, from parent: String) {
        guard lookupLog.note(child, from: parent) else { return }
        // Kept between launches only when the owner turns it on (Settings); otherwise this session only.
        if UserDefaults.standard.bool(forKey: Prefs.keepLookups) {
            try? page.store?.recordLookup(parent: TextNormalization.foldedKey(parent), child: child.stored)
        }
    }

    /// Lines of "Looked up from here" for the entry shown: word chains (결함 › 흠) and web searches.
    var lookedUpRows: [LookupLog.Row] {
        guard let q = lookupParent else { return [] }
        var rows = lookupLog.rows(for: q)
        // Lookups an earlier build kept under the typed phrase ("make up for") stay where they are (that key is
        // shared with dictionaries where the phrase is a real page) and show here too.
        if let typed = activePhrase?.typed {
            for r in lookupLog.rows(for: typed) where !rows.contains(r) { rows.append(r) }
        }
        return rows
    }

    /// What "Looked up from here" is kept under: the query, or the matched section when a longer phrase was typed.
    private var lookupParent: String? {
        if let f = activePhrase, f.typed != nil { return f.phrase }
        return trail.current?.query
    }

    func jumpBack() {
        guard let prompt = loopPrompt else { return }
        loopPrompt = nil
        jump(to: prompt.index)
    }

    func openAgain() {
        guard let prompt = loopPrompt else { return }
        loopPrompt = nil
        forwardSteps = []
        trail.pushAgain(prompt.query)
        openItemByStep[trail.steps.count - 1] = nil
        searchText = prompt.query
        Task { await load(trail.current!.request, preferredDictionary: prompt.preferredDictionary, via: .lookUp) }
    }

    func jump(to index: Int) {
        guard let step = trail.jump(to: index) else { return }
        forwardSteps = []
        loopPrompt = nil
        searchText = step.query
        let restore = openItemByStep[index]
        Task { await load(step.request, restoreItemID: restore) }
    }

    func back() {
        guard let leaving = trail.current, trail.canGoBack else { return }
        forwardSteps.append((leaving, openItemByStep[trail.steps.count - 1]))
        guard let step = trail.back() else { return }
        loopPrompt = nil
        searchText = step.query
        let restore = openItemByStep[trail.steps.count - 1]
        Task { await load(step.request, restoreItemID: restore) }
    }

    func forward() {
        guard let next = forwardSteps.popLast() else { return }
        loopPrompt = nil
        trail.append(next.step)
        searchText = next.step.query
        Task { await load(next.step.request, restoreItemID: next.item) }
    }

    func searchExactly() {
        guard let current = trail.current else { return }
        var step = current
        step.exactOnly = true
        trail.replaceCurrent(with: step)
        Task { await load(step.request) }
    }

    func openInKoreanEnglish() {
        guard let current = trail.current else { return }
        var step = current
        step.dictionaries = [.koreanEnglish]
        step.exactOnly = false
        trail.replaceCurrent(with: step)
        Task { await load(step.request) }
    }

    func backToDefaultDictionaries() {
        guard let current = trail.current else { return }
        var step = current
        step.dictionaries = nil
        step.exactOnly = false
        trail.replaceCurrent(with: step)
        Task { await load(step.request) }
    }

    func select(_ item: ResultItem) {
        clearSelection()
        // Another part of speech of the same entry: the owner wants the entry itself, not the phrase.
        if var f = phraseFocus, f.recordKey == recordKey(item), item.id != selectedItemID, !f.expanded { f.expanded = true; phraseFocus = f }
        selectedItemID = item.id
        rememberOpenItem()
        syncPage()
    }

    private func rememberOpenItem() {
        guard !trail.isEmpty else { return }
        openItemByStep[trail.steps.count - 1] = selectedItemID
    }

    func toggleGroup(_ d: DictionaryID) {
        if expandedGroups.contains(d) { expandedGroups.remove(d) } else { expandedGroups.insert(d) }
    }

    func showStartsWithForStem() {
        guard let outcome, let stem = outcome.startsWithStem else { return }
        let engine = self.engine
        let dicts = outcome.searched
        Task {
            let words = await Task.detached { engine.startsWith(stem, dictionaries: dicts) }.value
            self.noEntryStartsWith = words
        }
    }

    private func selectFirst(in dictionary: DictionaryID) {
        if let item = outcome?.groups.first(where: { $0.dictionary == dictionary })?.items.first {
            selectedItemID = item.id
            rememberOpenItem()
        }
    }

    private func load(_ request: LookupRequest, preferredDictionary: DictionaryID? = nil, context: String? = nil,
                      precomputed: LookupOutcome? = nil, restoreItemID: String? = nil, via: HistoryVia? = nil) async {
        generation += 1
        let mine = generation
        if onlineLookup != nil { showLocalDictionaries() }
        prepareNaver(request.query, via: via)
        isLoading = true
        let engine = self.engine
        let result: LookupOutcome
        if let precomputed { result = precomputed } else {
            result = await Task.detached(priority: .userInitiated) { engine.lookup(request) }.value
        }
        guard mine == generation else { return }
        isLoading = false
        outcome = result
        expandedGroups = []
        startsWithExpanded = false
        noEntryStartsWith = nil
        selection = nil
        phraseFocus = nil
        let inPreferred = preferredDictionary.flatMap { d in result.groups.contains { $0.dictionary == d } ? d : nil }
        if let restoreItemID, result.allItems.contains(where: { $0.id == restoreItemID }) {
            selectedItemID = restoreItemID
        } else {
            selectedItemID = result.defaultItem(in: inPreferred, context: context)?.id
        }
        rememberOpenItem()
        syncPage()
        applyCompareDefault()
        // History keeps a reference (dictionary, headword, homonym, how it was reached), only for lookups the owner made:
        // Back, Forward, crumb jumps and re-sorting the dictionaries are not lookups.
        if let via, via != .history, let item = selectedItem, !pageHeadword.isEmpty {
            history.record(dictionary: item.dictionary, headword: pageHeadword, homonym: activePhrase == nil ? pageHomonym : 0, via: via)
        }
    }

    // MARK: Selection bar

    func updateSelection(_ s: EntrySelection?) {
        selection = s
    }

    func clearSelection() {
        selection = nil
        clearSelectionToken += 1
    }

    /// Search web (selection bar, No entry): opens the browser and lists the search under Looked up from here.
    /// `openBrowser: false` is for snapshots and tests.
    func searchWeb(_ text: String, openBrowser: Bool = true) {
        guard let url = WebSearch.url(for: text) else { return }
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parent = lookupParent, !query.isEmpty { record(.web(String(query.prefix(120))), from: parent) }
        clearSelection()
        if isOffline {
            // Waits for the network, then opens (nothing is lost).
            pendingWebSearch = query
            pendingWebSearchFrom = trail.current?.query
            pendingWebSearchAt = Date()
            showToast(StatusCopy.webSearchWaiting)
            return
        }
        if openBrowser { NSWorkspace.shared.open(url) }
    }

    /// Opens a web search listed under Looked up from here again (not recorded twice).
    func reopenWebSearch(_ query: String) {
        if let url = WebSearch.url(for: query) { NSWorkspace.shared.open(url) }
    }

    /// Kept: visible, built in a later milestone.
    func notYet(_ what: String) {
        showToast("\(what) arrive in a later version. Nothing was saved.")
    }

    /// Mark studied (selection bar): every sense the selection touches. Self-test then covers their definitions.
    func markStudiedFromSelection() {
        guard let s = selection else { return }
        let senses = s.senses.isEmpty ? (s.sense.map { [$0] } ?? []) : s.senses
        clearSelection()
        guard !senses.isEmpty else {
            showToast("Select text inside a numbered sense to mark it studied.")
            return
        }
        showToast(page.markStudied(senses))
    }

    // MARK: Your page from the selection bar

    func noteFromSelection() {
        page.startNote(from: selection)
        clearSelection()
    }

    func cardFromSelection() {
        page.startCard(from: selection)
        clearSelection()
    }

    /// Across senses: one note, kept on each sense the selection touches.
    func noteOnSelectedSenses() {
        guard let s = selection else { return }
        page.startNote(from: s, onSenses: s.senses)
        clearSelection()
    }

    /// Across senses: one card per sense (Card principle 2), written one after another.
    func cardsForSelectedSenses() {
        guard let s = selection else { return }
        page.startCards(for: s.senses, quote: s.text)
        clearSelection()
    }

    /// Ask AI on the bar: puts the selection's word in the AI box (only a short selection is ever sent).
    func askAIFromSelection() {
        guard let s = selection else { return }
        aiSelection = TextNormalization.lookupQuery(fromSelection: s.text) ?? String(s.text.prefix(AIReference.maxSelection))
        page.aiQuestion = page.aiQuestion.isEmpty ? "How is “\(aiSelection ?? "")” used here?" : page.aiQuestion
        clearSelection()
    }

    /// The short selection the AI box asks about, if any.
    @Published var aiSelection: String?

    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func entryDidLoad() { entryLoads += 1 }

    // MARK: Links inside the entry

    /// x-dictionary:r:<record>:<dictionary id>[#xpointer…][:headword]
    func followDictionaryLink(href: String, title: String, text: String) {
        let dict = DictionaryID.allCases.first { href.contains($0.rawValue) }
        var word = title.isEmpty ? text : title
        if word.isEmpty, let last = href.split(separator: ":").last { word = String(last) }
        let cleaned = TextNormalization.displayHeadword(word, dictionary: dict ?? .english)
        lookUpFromEntry(cleaned, preferredDictionary: dict, via: .link)
    }
}
