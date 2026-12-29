import Foundation
import MacDictKit

/// Compare mode (C): the review navigator, the open word's refined entry with the owner's feedback, and the line-up
/// between refined senses and the Korean–English senses on the left. Feedback is saved at once through `ReviewCenter`
/// (the local store first, then `<refined folder>/../feedback/<word>.json`).
@MainActor
final class ReviewModel: ObservableObject {
    @Published var compareOn = false
    /// The optional third column.
    @Published var showNOAD = false
    /// Your page beside the columns (hidden in Compare so the two columns have room).
    @Published var showPage = false
    @Published private(set) var rows: [ReviewRow] = []
    @Published var filter = ReviewFilter()
    @Published private(set) var word = ""
    @Published private(set) var context: ReviewContext?
    @Published private(set) var keSenses: [KESenseKey] = []
    @Published private(set) var selectedSenseID: String?
    /// A "left out" row in focus (index into `droppedRows`).
    @Published private(set) var selectedDropped: Int?
    @Published private(set) var outline = CompareOutline()
    /// The right column scrolls to this refined sense (or "dropped.N").
    @Published private(set) var scrollTarget: ScrollTarget?
    /// The Korean–English record on the left when the owner picked another homonym (nil = the one the word opened on).
    @Published var leftRecordIndex: Int?
    /// Milliseconds the last word switch took, from the request to the entry being up (Compare is meant to stay under 300).
    @Published private(set) var lastSwitchMillis: Int?
    /// Feedback export problem, shown quietly (the owner's words are safe in the store).
    @Published private(set) var exportNote: String?

    // MARK: Learning (the default) vs review tools

    /// Compare ▸ Review: verdicts, feedback tags and comments, the navigator. Off by default: Compare is for learning the word.
    /// The app remembers it across launches (`persistReview`); snapshots and tests do not.
    @Published var reviewOn = false {
        didSet { if persistReview, reviewOn != oldValue { UserDefaults.standard.set(reviewOn, forKey: Self.reviewKey) } }
    }
    var persistReview = false
    static let reviewKey = "CompareReviewTools"
    /// Learning view: the whole Korean–English entry beside the rewrite instead of only the sense(s) it maps from.
    @Published var keExpanded = false
    /// The Korean–English sense(s) the selected refined sense maps from, as the dictionary's own HTML (one per sense).
    @Published private(set) var keFocus: [KEFragment] = []
    /// The pronunciation printed in the Korean–English entry ("əténd"), read from its text.
    @Published private(set) var kePronunciation = ""
    /// Refined senses of the open word the owner marked as known (store table `known_sense`).
    @Published private(set) var known: Set<String> = []
    /// Notes opened past their first clause.
    @Published var expandedNotes: Set<String> = []
    /// The dictionary example picked for a card, per refined sense id (example index).
    @Published var pickedExample: [String: Int] = [:]

    /// The Korean–English senses as the entry reported them (for the card editor's sense and front, "attend (V1)").
    private(set) var keEntrySenses: [EntrySense] = []

    struct KEFragment: Equatable { var key: String; var label: String; var html: String }

    struct ScrollTarget: Equatable { var id: String; var token: Int }

    private(set) var center: ReviewCenter
    private let page: PageModel
    weak var reader: ReaderModel?
    /// Snapshots and tests write feedback elsewhere than next to the refined folder.
    var feedbackFolderOverride: URL? { didSet { syncLibrary(force: true) } }
    private var token = 0
    private var pendingSelect: String?
    private var switchStart: Date?
    private var navigatorRefresh: Task<Void, Never>?
    /// KE homonym of the record on the left (nil when the entry has a single, unnumbered one).
    private(set) var keHomonym: Int?

    init(page: PageModel) {
        self.page = page
        self.center = ReviewCenter(store: page.store, library: page.refinedLibrary)
    }

    // MARK: Library and rows

    /// Follows Settings ▸ Refined entries folder (and the snapshots' own library).
    func syncLibrary(force: Bool = false) {
        let lib = page.refinedLibrary
        if force || lib.folder?.standardizedFileURL != center.library.folder?.standardizedFileURL {
            center.use(library: lib, feedbackFolder: feedbackFolderOverride)
        }
    }

    func reloadRows() {
        syncLibrary()
        rows = center.rows()
        if rows.isEmpty { return }
        context = word.isEmpty ? nil : center.context(for: word)
    }

    var filteredRows: [ReviewRow] { filter.apply(rows) }

    var counts: (notReviewed: Int, needsWork: Int, approved: Int) { ReviewNavigator.counts(rows) }

    /// The folder feedback goes to, for the quiet footer ("saved to …/feedback").
    var feedbackFolderName: String? { center.feedbackFolder.map { ($0.path as NSString).abbreviatingWithTildeInPath } }

    // MARK: The open word

    func wordChanged(_ w: String?) {
        let key = (w ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        let same = key == word
        word = key
        syncLibrary()
        context = key.isEmpty ? nil : center.context(for: key)
        if !same {
            keSenses = []; selectedSenseID = nil; selectedDropped = nil; outline = CompareOutline(); leftRecordIndex = nil; pendingSelect = nil
            keFocus = []; kePronunciation = ""; expandedNotes = []; pickedExample = [:]
            known = (try? page.store?.knownSenses(word: key)) ?? []
        }
        if let start = switchStart, !key.isEmpty { lastSwitchMillis = Int(Date().timeIntervalSince(start) * 1000) }
        navigatorRefresh?.cancel()
        guard compareOn else { return }
        // A navigator jump opens a row we already have. Its file was just checked by
        // context(for:). Coalesce scans of the rest of the library while stepping with j/k.
        if switchStart != nil, let context, let row = rows.first(where: { $0.word == key }),
           row.roundLabel == context.info.roundLabel, row.updatedSinceReview == context.updatedSinceReview,
           row.status == context.review.verdict, row.hasNotes == context.review.senses.values.contains(where: { !$0.isEmpty }) {
            navigatorRefresh = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                guard let self, self.compareOn else { return }
                let fresh = self.center.rows()
                if fresh != self.rows { self.rows = fresh }
            }
        } else {
            rows = center.rows()
        }
    }

    /// A refined file appeared or changed on disk (an auto-rewrite finished): the navigator and the open word follow.
    func refinedFileChanged() {
        syncLibrary()
        rows = center.rows()
        context = word.isEmpty ? nil : center.context(for: word)
    }

    /// Navigator row or j / k: open that word through the normal lookup.
    func open(_ w: String) {
        guard w != word || context == nil else { return }
        switchStart = Date()
        reader?.openRefinedWord(w)
    }

    func move(_ step: Int) {
        if let next = ReviewNavigator.move(from: word.isEmpty ? nil : word, in: filteredRows, step: step), next != word { open(next) }
    }

    /// The entry on the left finished loading: how long the switch took.
    func entryLoaded() {
        if let start = switchStart { lastSwitchMillis = Int(Date().timeIntervalSince(start) * 1000); switchStart = nil }
    }

    // MARK: Line-up (refined sense <-> Korean–English sense)

    func keSensesReported(_ list: [EntrySense], homonym: Int?) {
        keEntrySenses = list
        let keys = list.map { KESenseKey(pos: $0.pos, posLabel: $0.posLabel, n: $0.number) }
        guard keys != keSenses || homonym != keHomonym else { return }
        keSenses = keys
        keHomonym = homonym
        if let id = pendingSelect { pendingSelect = nil; selectSense(id) } else if let id = selectedSenseID { selectSense(id, scroll: false) }
        // Learning: the first sense is in focus from the start, so its Korean–English sense is beside it.
        else if !reviewOn, let first = context?.entry.allSenses.first(where: { !known.contains($0.id) }) ?? context?.entry.allSenses.first {
            selectSense(first.id, scroll: false)
        }
    }

    func pronunciationReported(_ p: String) { if p != kePronunciation { kePronunciation = p } }

    /// The left entry posted the HTML of the senses it outlines (learning view shows only those).
    func keFragmentsReported(_ items: [KEFragment]) { if items != keFocus { keFocus = items } }

    func isKnown(_ id: String) -> Bool { known.contains(id) }

    /// Marks a refined sense as known (it folds to one line) or not; kept in the store, per word and sense id.
    func toggleKnown(_ id: String) {
        guard !word.isEmpty else { return }
        let now = !known.contains(id)
        try? page.store?.setKnown(now, word: word, senseID: id)
        known = (try? page.store?.knownSenses(word: word)) ?? (now ? known.union([id]) : known.subtracting([id]))
    }

    /// Make a card: the card editor (Your page) on the Korean–English sense this refined sense maps from, prefilled only with
    /// the front and the dictionary example the owner picked (never a sentence the rewrite wrote). The owner writes the rest.
    func makeCard(senseID id: String) {
        guard let ctx = context, let item = ctx.entry.allSenses.first(where: { $0.id == id }) else { return }
        let key = mapping[id]?.first
        let s = key.flatMap { k in keEntrySenses.first { $0.pos == k.pos && $0.number == k.n } ?? page.senses.first { $0.pos == k.pos && $0.number == k.n } }
        let ex = pickedExample[id].flatMap { $0 < item.sense.examples.count ? item.sense.examples[$0] : nil }
        let from = ex.flatMap(LearningText.dictionarySource(of:))
        page.startCard(sense: s, example: from == nil ? nil : ex?.en, exampleFrom: from)
        showPage = true
    }

    func toggleNote(_ id: String) {
        if expandedNotes.contains(id) { expandedNotes.remove(id) } else { expandedNotes.insert(id) }
    }

    /// refined sense id → the Korean–English senses on the left that it maps from.
    var mapping: [String: [KESenseKey]] {
        guard let ctx = context else { return [:] }
        var m: [String: [KESenseKey]] = [:]
        for (id, _, s) in ctx.entry.allSenses { m[id] = KEMapResolver.resolve(s.keMap, in: keSenses, recordHomonym: keHomonym) }
        return m
    }

    /// The refined sense's `ke_map` entries that cannot be placed in the entry on the left, and why it might be.
    func unresolved(_ sense: RefinedEntry.Sense) -> [String] {
        sense.keMap.filter { KEMapResolver.resolve([$0], in: keSenses, recordHomonym: keHomonym).isEmpty }
    }

    /// Dropped Korean–English senses of the whole entry, with the reason.
    var droppedRows: [(ke: String, reason: String, keys: [KESenseKey])] {
        guard let ctx = context else { return [] }
        return ctx.entry.sections.flatMap { sec in
            sec.dropped.map { d in (d.ke, d.reason, KEMapResolver.resolve([d.ke], in: keSenses, recordHomonym: keHomonym)) }
        }
    }

    private func outlineKeys(_ keys: [KESenseKey]) -> [String] { keys.map { "\($0.pos).\($0.n)" } }

    /// A refined sense was clicked: outline its Korean–English senses on the left and scroll to the first.
    func selectSense(_ id: String, scroll: Bool = true) {
        guard let ctx = context, let item = ctx.entry.allSenses.first(where: { $0.id == id }) else { return }
        // A sense that maps from another homonym: show that homonym on the left first, then outline.
        if let h = KEMapResolver.homonym(of: item.sense.keMap), let current = keHomonym, h != current, let reader, reader.switchCompareHomonym(to: h) {
            pendingSelect = id; selectedSenseID = id; selectedDropped = nil
            return
        }
        selectedSenseID = id
        selectedDropped = nil
        token += 1
        let keys = KEMapResolver.resolve(item.sense.keMap, in: keSenses, recordHomonym: keHomonym)
        outline = CompareOutline(keys: outlineKeys(keys), scroll: scroll, token: token)
    }

    /// A Korean–English sense was clicked on the left: select the refined sense(s) that map from it (or the dropped row).
    func keClicked(pos: Int, n: Int) {
        guard let ctx = context else { return }
        let key = keSenses.first { $0.pos == pos && $0.n == n }
        let map = mapping
        token += 1
        if let hit = ctx.entry.allSenses.first(where: { map[$0.id]?.contains { $0.pos == pos && $0.n == n } == true }) {
            selectedSenseID = hit.id; selectedDropped = nil
            scrollTarget = ScrollTarget(id: hit.id, token: token)
            let all = map[hit.id] ?? []
            outline = CompareOutline(keys: outlineKeys(all), scroll: false, token: token)
            return
        }
        if let i = droppedRows.firstIndex(where: { row in row.keys.contains { $0.pos == pos && $0.n == n } }) {
            selectedDropped = i; selectedSenseID = nil
            scrollTarget = ScrollTarget(id: "dropped.\(i)", token: token)
        } else {
            selectedSenseID = nil; selectedDropped = nil
        }
        outline = CompareOutline(keys: key.map { outlineKeys([$0]) } ?? [], scroll: false, token: token)
    }

    /// A "left out" row was clicked: outline that Korean–English sense on the left.
    func selectDropped(_ i: Int) {
        let rows = droppedRows
        guard i < rows.count else { return }
        selectedDropped = i; selectedSenseID = nil
        token += 1
        outline = CompareOutline(keys: outlineKeys(rows[i].keys), scroll: true, token: token)
    }

    // MARK: Feedback (saved instantly)

    private func saved(_ ok: Bool) {
        context = center.context(for: word)
        rows = center.rows()
        exportNote = center.lastExportError.map { _ in "Saved here; the feedback file could not be written yet." }
        _ = ok
    }

    func toggleTag(_ tag: FeedbackTag, senseID: String) { saved(center.toggleTag(tag, senseID: senseID, word: word)) }
    func setSenseComment(_ text: String, senseID: String) { saved(center.setSenseComment(text, senseID: senseID, word: word)) }
    func setEntryComment(_ text: String) { saved(center.setEntryComment(text, word: word)) }

    /// Approve / Needs work; choosing the same one again clears it back to "not reviewed".
    func setVerdict(_ v: ReviewStatus) {
        let now = context?.review.verdict ?? .notReviewed
        saved(center.setVerdict(now == v ? .notReviewed : v, word: word))
    }

    func senseNote(_ id: String) -> EntryReview.SenseNote { context?.review.senses[id] ?? EntryReview.SenseNote() }
}
