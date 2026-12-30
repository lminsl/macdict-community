import AppKit
import Combine
import Foundation
import MacDictKit
import SwiftUI

/// The small mark on a History row for a word that has a refined file.
enum RefinedBadge: Equatable {
    case refined, auto

    var text: String {
        switch self {
        case .refined: "refined"
        case .auto: "auto"
        }
    }
}

/// History (the top bar's History dropdown, Go ▸ History, ⌘Y): the words looked up across days, kept as references only (headword, dictionary, homonym, when,
/// how many times, how it was reached). Recording, the list the panel shows (days, search, filter, selection), pause and clear.
@MainActor
final class HistoryModel: ObservableObject {
    @Published private(set) var isOpen = false
    @Published var query = "" { didSet { if query != oldValue { rebuild() } } }
    @Published var filter: HistoryFilter = .all { didSet { if filter != oldValue { rebuild() } } }
    @Published private(set) var groups: [HistoryDayGroup] = []
    @Published private(set) var todayVocabulary: [HistoryEntry] = []
    private var vocabularyObserver: AnyCancellable?
    @Published var selectedID: Int64?
    @Published private(set) var total = 0
    @Published private(set) var shown = 0
    @Published private(set) var paused = false
    @Published private(set) var backups: [HistoryBackupBatch] = []
    /// How long the last load took (the 5,000-row test and the snapshot checks read it).
    private(set) var lastLoadSeconds: Double = 0

    private(set) var all: [HistoryEntry] = []
    private(set) var sets = HistoryBadgeSets()
    private let page: PageModel
    private let recorder: HistoryRecorder
    private var refinedCache: [String: RefinedBadge?] = [:]
    private nonisolated(unsafe) var defaultsObserver: NSObjectProtocol?
    var onOpen: ((HistoryEntry) -> Void)?
    var now: () -> Date = { Date() }

    init(page: PageModel, recorder: HistoryRecorder? = nil) {
        self.page = page
        self.recorder = recorder ?? HistoryRecorder(store: page.store, isPaused: { UserDefaults.standard.bool(forKey: Prefs.pauseHistory) },
                                                   calendar: .autoupdatingCurrent)
        let center = NotificationCenter.default
        vocabularyObserver = center.publisher(for: .NSCalendarDayChanged)
            .merge(with: center.publisher(for: NSApplication.didBecomeActiveNotification),
                   center.publisher(for: .NSSystemTimeZoneDidChange))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshTodayVocabulary() }
        paused = UserDefaults.standard.bool(forKey: Prefs.pauseHistory)
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPaused() }
        }
    }

    private var store: PageStore? { page.store }

    func refreshPaused() {
        let p = UserDefaults.standard.bool(forKey: Prefs.pauseHistory)
        if p != paused { paused = p }
    }

    /// Settings ▸ Pause history, and the panel's Resume.
    func setPaused(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Prefs.pauseHistory)
        paused = on
    }

    // MARK: Recording

    /// Called after every lookup the owner makes. Returns true when it was kept (not paused, not empty).
    @discardableResult
    func record(dictionary: DictionaryID, headword: String, homonym: Int, via: HistoryVia) -> Bool {
        let kept = recorder.record(dictionary: dictionary, headword: headword, homonym: homonym, via: via)
        if kept {
            if isOpen { reload() } else { refreshTodayVocabulary() }
        }
        return kept
    }

    func refreshTodayVocabulary() {
        let entries = (try? store?.vocabulary(on: now(), calendar: recorder.calendar)) ?? []
        if entries != todayVocabulary { todayVocabulary = entries }
    }

    // MARK: Panel

    func toggle() { isOpen ? close() : open() }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        reload()
    }

    func close() {
        isOpen = false
        query = ""
    }

    /// Reads the rows and the badge sets again (the panel opens, a word is recorded, history is cleared or restored).
    func reload() {
        let started = Date()
        refreshTodayVocabulary()
        all = (try? store?.history(limit: 20_000)) ?? []
        total = (try? store?.historyCount()) ?? all.count
        var s = HistoryBadgeSets()
        if let b = try? store?.historyBadgeSets() { s.notes = b.notes; s.cards = b.cards; s.studied = b.studied }
        s.refined = Set(page.refinedLibrary.words.map { TextNormalization.rewriteKey($0) })
        sets = s
        refinedCache = [:]
        backups = (try? store?.historyBackups()) ?? []
        rebuild()
        lastLoadSeconds = Date().timeIntervalSince(started)
    }

    /// The count and backups only (Settings), without reading every row.
    func refreshSummary() {
        total = (try? store?.historyCount()) ?? 0
        backups = (try? store?.historyBackups()) ?? []
        refreshPaused()
    }

    private func rebuild() {
        let list = HistoryList.filtered(all, query: query, filter: filter, sets: sets)
        shown = list.count
        groups = HistoryList.groups(list, now: now())
        if let id = selectedID, !list.contains(where: { $0.id == id }) { selectedID = nil }
    }

    var visible: [HistoryEntry] { groups.flatMap(\.entries) }

    // MARK: Rows

    /// "refined" / "auto" for a row, read from the refined file only when the row is drawn.
    func refinedBadge(_ e: HistoryEntry) -> RefinedBadge? {
        guard !e.isKorean, sets.hasRefinedFile(e) else { return nil }
        if let cached = refinedCache[e.key] { return cached }
        var badge: RefinedBadge?
        if let url = page.refinedLibrary.fileURL(for: e.headword) {
            switch AutoEntryFile.state(at: url) {
            case .auto?: badge = .auto
            case .pilot?: badge = .refined
            default: badge = nil
            }
        }
        refinedCache[e.key] = badge
        return badge
    }

    /// The row's tooltip: where and how it was reached.
    func detail(_ e: HistoryEntry) -> String {
        var parts = [e.dictionary.displayName, e.count > 1 ? "\(e.count) times that day" : "once that day", "reached by " + e.lastVia.label]
        if e.firstVia != e.lastVia { parts[2] += " (first by \(e.firstVia.label))" }
        return parts.joined(separator: " · ")
    }

    // MARK: Keyboard

    func move(_ delta: Int) {
        selectedID = HistoryList.move(selected: selectedID, in: visible.map(\.id), by: delta)
    }

    /// Opens the word and closes the dropdown.
    func open(_ e: HistoryEntry) {
        selectedID = e.id
        onOpen?(e)
        close()
    }

    /// Return: opens the selected row, or the first one when nothing is selected yet.
    func openSelected() {
        let list = visible
        guard let e = list.first(where: { $0.id == selectedID }) ?? list.first else { return }
        open(e)
    }

    /// Escape: clears the search first, then closes the dropdown.
    func escape() {
        if !query.isEmpty { query = "" } else { close() }
    }

    // MARK: Clear history… (moved to a backup table, never deleted)

    /// Returns how many rows moved to the backup.
    @discardableResult
    func clearAll() -> Int {
        let n = (try? store?.clearHistory(at: now())) ?? 0
        reload()
        return n
    }

    /// Puts the most recent cleared batch back.
    @discardableResult
    func restoreLast() -> Int {
        guard let batch = backups.first else { return 0 }
        let n = (try? store?.restoreHistory(clearedAt: batch.clearedAt, at: now())) ?? 0
        reload()
        return n
    }
}
