import AppKit
import MacDictKit
import Network
import os
import SwiftUI

/// Keys in the app's user defaults (Settings).
enum Prefs {
    /// Settings ▸ English words: English (NOAD) first instead of Korean–English first.
    static let englishFirst = "EnglishFirst"
    /// Settings ▸ Reopen the last word when MacDict opens. Off unless the owner turns it on.
    static let reopenLastWord = "ReopenLastWord"
    /// The last typed word, kept only while `reopenLastWord` is on.
    static let lastWord = "LastWord"
    /// Settings ▸ Keep "Looked up from here" between launches. Off: kept for this session only.
    static let keepLookups = "KeepLookedUpFromHere"
    /// Settings ▸ Refined entries folder (refined/<word>.json).
    static let refinedFolder = "RefinedFolder"
    /// The Production checkbox of the last new card the owner saved (the next card starts the same way).
    static let lastProduction = "LastCardProduction"
    /// Settings ▸ Show difficulty dots (AI estimate). On unless the owner hides them (Settings or the legend's Hide).
    static let showDifficulty = "ShowDifficultyDots"
    /// Settings ▸ Rewrite new words automatically (A · auto-rewrite). On unless the owner turns it off.
    static let autoRewrite = "AutoRewriteNewWords"
    /// Settings ▸ Pause history: lookups are not added to History while on. Off unless the owner turns it on.
    static let preloadNaver = "PreloadNaver"
    static let pauseHistory = "PauseHistory"
}

let appLog = Logger(subsystem: "org.macdict.community", category: "app")

/// AppKit lifecycle: one main window (SwiftUI inside), a standard menu bar, Settings, About,
/// the "Look Up in MacDict Community" service and macdict-community://lookup?q=word links.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSWindowDelegate {
    let model = ReaderModel(engine: LookupEngine(backend: SystemDictionaryBackend(), speller: SystemSpellingGuesser()))
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var termSource: DispatchSourceSignal?
    /// A word that arrived from outside (link, service) before or during launch wins over --lookup / reopen.
    private var externalWordArrived = false

    // MARK: Launch

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = MainMenu.build()
        model.prefetchNaverEnabled = UserDefaults.standard.bool(forKey: Prefs.preloadNaver)
        model.setEnglishFirst(UserDefaults.standard.bool(forKey: Prefs.englishFirst))
        // Compare opens only on request.
        model.compareByDefaultForKE = false
        // Compare ▸ Review (off by default), remembered across launches.
        model.review.reviewOn = UserDefaults.standard.bool(forKey: ReviewModel.reviewKey)
        model.review.persistReview = true
        handleTermSignal()
    }

    /// Offline / online (the entry says so calmly; web searches wait and open when the network is back).
    private let pathMonitor = NWPathMonitor()

    private func watchNetwork() {
        let model = self.model
        pathMonitor.pathUpdateHandler = { path in
            let offline = path.status != .satisfied
            DispatchQueue.main.async { MainActor.assumeIsolated { if model.isOffline != offline { model.isOffline = offline } } }
        }
        pathMonitor.start(queue: DispatchQueue(label: "org.macdict.community.network"))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        watchNetwork()
        installCompareKeys()
        showMainWindow(nil)
        if !externalWordArrived {
            if let word = LaunchOptions.initialWord {
                model.lookUpExternal(word, via: .url)
            } else if UserDefaults.standard.bool(forKey: Prefs.reopenLastWord),
                      let word = UserDefaults.standard.string(forKey: Prefs.lastWord), !word.isEmpty {
                // Reopening the last word is not a new lookup: History does not count it.
                model.lookUpExternal(word, via: nil)
            }
        }
        NSApp.activate()
        if let mark = ProcessInfo.processInfo.environment["MACDICT_COMMUNITY_LAUNCH_MARK"] {
            // Optional marker for measuring launch time: seconds since 1970 when the window is up.
            try? String(Date().timeIntervalSince1970).write(toFile: mark, atomically: true, encoding: .utf8)
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    /// Closing the window keeps MacDict running, like other single-window Mac apps; the Dock icon reopens it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow(nil) }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Prefs.reopenLastWord), let word = model.trail.root?.query {
            defaults.set(word, forKey: Prefs.lastWord)
        } else {
            defaults.removeObject(forKey: Prefs.lastWord)
        }
        mainWindow?.saveFrame(usingName: MainWindow.autosaveName)
        // A rewrite in progress stops (its CLI is killed) and stays on the job list for the next launch.
        model.page.rewriteCoordinator?.cancelNow()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        appLog.info("MacDict quit cleanly")
    }

    /// `kill -TERM` (scripts, logout tools) goes through the normal Quit path.
    private func handleTermSignal() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        source.resume()
        termSource = source
    }

    // MARK: Windows

    @objc func showMainWindow(_ sender: Any?) {
        let window = mainWindow ?? MainWindow.make(model: model, delegate: self)
        mainWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings(_ sender: Any?) {
        if settingsWindow == nil {
            let view = SettingsView(history: model.history, onPreloadChange: { [weak self] in self?.model.prefetchNaverEnabled = $0 }) { [weak self] englishFirst in self?.model.setEnglishFirst(englishFirst) }
            let hosting = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Settings"
            window.contentView = hosting
            window.isReleasedWhenClosed = false
            window.center()
            window.setFrameAutosaveName("MacDictSettings")
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc func showAbout(_ sender: Any?) {
        let credits = NSMutableAttributedString(
            string: "Read · Keep.\nA reader for the Korean–English, Korean and English dictionaries built into macOS.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        credits.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate()
    }

    @objc func showHelp(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "MacDict Community Help"
        alert.informativeText = """
        Type a word and press Return. Select text in an entry to look it up, search the web or keep it.

        ⌘K, ⌘L or ⌘F   Look up a new word
        ⌘[  ⌘]       Back and Forward through your lookups
        ⌘Y            History: every word you looked up, by day (↑ ↓ to move, Return to open)
        ⌘\\            Compare mode: the original beside the refined rewrite (j / k: next / previous word)
        ⌘,            Settings

        From other apps: select a word and choose Services ▸ Look Up in MacDict Community, \
        or open a link like macdict-community://lookup?q=word.
        """
        alert.addButton(withTitle: "OK")
        if let window = mainWindow, window.isVisible {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    // MARK: Go menu

    @objc func toggleCompare(_ sender: Any?) {
        showMainWindow(nil)
        model.toggleCompare()
    }

    /// Compare mode: j / k move to the next / previous refined word, except while the owner is typing in a field.
    private var keyMonitor: Any?
    private func installCompareKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, MainActor.assumeIsolated({ self.model.review.compareOn && self.model.onlineLookup == nil }), event.window === self.mainWindow else { return event }
            let typing = (event.window?.firstResponder as? NSTextView)?.isEditable == true
            let flags = event.modifierFlags
            guard let key = CompareKey.action(characters: event.charactersIgnoringModifiers ?? "", command: flags.contains(.command),
                                              control: flags.contains(.control), option: flags.contains(.option), typing: typing) else { return event }
            MainActor.assumeIsolated { self.model.review.move(key == .nextWord ? 1 : -1) }
            return nil
        }
    }

    @objc func showHistory(_ sender: Any?) {
        showMainWindow(nil)
        model.toggleHistory()
    }

    @objc func goBack(_ sender: Any?) { model.back() }
    @objc func goForward(_ sender: Any?) { model.forward() }

    @objc func lookUp(_ sender: Any?) {
        showMainWindow(nil)
        model.focusSearch()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(goBack(_:)): return model.canGoBack && mainWindow?.isVisible == true
        case #selector(goForward(_:)): return model.canGoForward && mainWindow?.isVisible == true
        case #selector(showHistory(_:)): menuItem.state = model.history.isOpen ? .on : .off; return mainWindow?.isVisible == true
        case #selector(toggleCompare(_:)): menuItem.state = model.review.compareOn ? .on : .off; return true
        default: return true
        }
    }

    // MARK: From other apps

    /// macdict-community://lookup?q=word (also macdict-community://word).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let word = MacDictURL.word(from: url) else {
                appLog.info("Ignored a link that is not macdict-community://lookup")
                continue
            }
            externalWordArrived = true
            // The word itself is never logged: what the owner looks up stays out of the system log.
            appLog.info("Link lookup received")
            lookUpFromOutside(word, via: .url)
        }
    }

    /// Services ▸ Look Up in MacDict Community (NSServices in Info.plist, NSMessage = lookUpInMacDict).
    @objc func lookUpInMacDict(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error.pointee = "No text was selected." as NSString
            return
        }
        externalWordArrived = true
        appLog.info("Service lookup received")
        lookUpFromOutside(text, via: .service)
    }

    private func lookUpFromOutside(_ word: String, via: HistoryVia) {
        showMainWindow(nil)
        model.lookUpExternal(word, via: via)
        NSApp.activate()
    }
}

enum MacDictURL {
    /// The word in macdict-community://lookup?q=word, macdict-community://lookup/word or macdict-community://word.
    static func word(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "macdict-community",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        // Form-style links (q=ice+cream) mean a space; an encoded %2B stays a real "+" (C%2B%2B → C++).
        if let q = parts.percentEncodedQuery { parts.percentEncodedQuery = q.replacingOccurrences(of: "+", with: "%20") }
        var word: String?
        if let q = parts.queryItems?.first(where: { $0.name == "q" || $0.name == "word" })?.value {
            word = q
        } else if parts.host?.lowercased() == "lookup" {
            word = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        } else {
            word = [parts.host, parts.path].compactMap { $0 }.joined().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        guard let w = word?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty, w.count <= 200 else { return nil }
        return w
    }
}

@MainActor
enum MainWindow {
    static let autosaveName = "MacDictMain"
    static let minSize = NSSize(width: 1100, height: 680)

    static func make(model: ReaderModel, delegate: NSWindowDelegate) -> NSWindow {
        let hosting = NSHostingView(rootView: ContentView(model: model)
            .frame(minWidth: minSize.width, minHeight: minSize.height))
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "MacDict Community"
        // The reading window is paper-and-ink by design; menus, About, Settings and alerts follow the system.
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.contentMinSize = minSize
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.delegate = delegate
        // Size and position come back on relaunch; the first launch fits the screen and centers.
        if !window.setFrameUsingName(autosaveName) {
            if let visible = NSScreen.main?.visibleFrame {
                let size = NSSize(width: min(1440, visible.width), height: min(900, visible.height))
                window.setFrame(NSRect(origin: visible.origin, size: size), display: false)
            }
            window.center()
        }
        window.setFrameAutosaveName(autosaveName)
        return window
    }
}

enum LaunchOptions {
    /// `MacDict --lookup fault` opens with a word.
    static var initialWord: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--lookup"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

/// Settings (⌘,): small on purpose.
struct SettingsView: View {
    @AppStorage(Prefs.englishFirst) private var englishFirst = false
    @AppStorage(Prefs.reopenLastWord) private var reopenLastWord = false
    @AppStorage(Prefs.keepLookups) private var keepLookups = false
    @AppStorage(Prefs.refinedFolder) private var refinedFolder = ""
    @AppStorage(Prefs.showDifficulty) private var showDifficulty = true
    @AppStorage("CommunityAnthropicModel") private var apiModel = ""
    @AppStorage(Prefs.autoRewrite) private var autoRewrite = false
    @AppStorage(Prefs.preloadNaver) private var preloadNaver = false
    @AppStorage(Prefs.pauseHistory) private var pauseHistory = false
    @ObservedObject var history: HistoryModel
    // CLT-only toolchain: no @State macro, so the editable bits live in a small observable object.
    @StateObject private var st = SettingsState()
    var onPreloadChange: (Bool) -> Void
    var onEnglishFirstChange: (Bool) -> Void

    private var ankiDeck: String { get { st.ankiDeck } nonmutating set { st.ankiDeck = newValue } }
    private var ankiCheck: String { get { st.ankiCheck } nonmutating set { st.ankiCheck = newValue } }
    private var aiKey: String { get { st.aiKey } nonmutating set { st.aiKey = newValue } }
    private var aiSetUp: Bool { get { st.aiSetUp } nonmutating set { st.aiSetUp = newValue } }

    private func saveAnki() {
        // A hand-edited anki.json that doesn't parse is left as it is (the owner fixes it; nothing is overwritten).
        guard AnkiConfig.loadProblem() == nil else { return }
        var c = AnkiConfig.load()
        c.deck = ankiDeck.trimmingCharacters(in: .whitespaces).isEmpty ? "Default" : ankiDeck
        try? c.save()
    }

    /// Reads only: version, decks and the note type's fields.
    private func checkAnki() {
        saveAnki()
        let c = AnkiConfig.load()
        let client = AnkiConnect(endpoint: URL(string: c.endpoint) ?? URL(string: "http://127.0.0.1:8765")!)
        ankiCheck = "Checking…"
        Task { @MainActor in
            do {
                _ = try await client.version()
                let decks = try await client.deckNames()
                let fields = try await client.modelFieldNames(c.modelName)
                ankiCheck = (decks.contains(c.deck) ? "Deck \(c.deck) found. " : "No deck named \(c.deck). ") + "\(c.modelName): \(fields.joined(separator: " · "))"
            } catch {
                ankiCheck = "\(error)"
            }
        }
    }

    private func saveProviders(_ p: AIProviderSettings) {
        st.aiProviders = p
        p.save()
        st.refreshStatuses()
    }

    @ViewBuilder private func providerRow(_ id: AIProviderID, index: Int) -> some View {
        let p = st.aiProviders
        let on = Binding(get: { !st.aiProviders.disabled.contains(id) }, set: { v in
            var n = st.aiProviders; if v { n.disabled.remove(id) } else { n.disabled.insert(id) }; saveProviders(n)
        })
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text("\(index + 1).").foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
                Toggle(id.displayName, isOn: on).frame(width: 130, alignment: .leading)
                Text(st.statuses[id]?.summary() ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Button { saveProviders(p.moved(id, by: -1)) } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.borderless).disabled(index == 0).help("Ask \(id.displayName) earlier")
                Button { saveProviders(p.moved(id, by: 1)) } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.borderless).disabled(index == p.order.count - 1).help("Ask \(id.displayName) later")
                Button(st.testing.contains(id) ? "Testing…" : "Test") { st.test(id) }
                    .disabled(st.testing.contains(id) || p.disabled.contains(id)).help("Sends one tiny prompt to \(id.displayName) only.")
            }
            Group {
                if id == .anthropicAPI {
                    TextField("Anthropic model ID", text: $apiModel).frame(width: 280)
                    if aiSetUp {
                        HStack {
                            Text("Key in your Keychain").foregroundStyle(.secondary)
                            Button("Remove key") { AIKeyStore.setKey(""); aiSetUp = AIKeyStore.isSetUp; st.refreshStatuses() }
                        }
                    } else {
                        HStack {
                            SecureField("Anthropic API key (optional)", text: $st.aiKey).frame(width: 220)
                            Button("Save to Keychain") { AIKeyStore.setKey(aiKey); aiKey = ""; aiSetUp = AIKeyStore.isSetUp; st.refreshStatuses() }
                                .disabled(aiKey.isEmpty)
                        }
                    }
                } else {
                    TextField("Path", text: Binding(get: { st.aiProviders.paths[id] ?? "" }, set: { v in
                        var n = st.aiProviders; n.paths[id] = v.isEmpty ? nil : v; saveProviders(n)
                    }), prompt: Text("Auto: ~/.local/bin, /opt/homebrew/bin, /usr/local/bin")).frame(width: 300)
                }
                if let r = st.testResults[id] { Text(r).foregroundStyle(.secondary).lineLimit(2) }
            }
            .font(.caption)
            .padding(.leading, 26)
        }
    }

    var body: some View {
        Form {
            Picker("English words:", selection: $englishFirst) {
                Text("Korean–English first, then English").tag(false)
                Text("English first, then Korean–English").tag(true)
            }
            .pickerStyle(.radioGroup)
            Text("Korean words always open in the Korean dictionary.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer().frame(height: 8)
            Toggle("Preload Naver on search", isOn: $preloadNaver)
                .onChange(of: preloadNaver) { onPreloadChange(preloadNaver) }
            Text("Sends submitted words and selected lookups to Naver before you open its tab.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 420, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Toggle("Reopen the last word when MacDict opens", isOn: $reopenLastWord)
            Text("When on, MacDict remembers only the word you typed, nothing from the entry.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Keep “Looked up from here” between launches", isOn: $keepLookups)
            Text("Off: those words are kept for this session only.")
                .font(.caption).foregroundStyle(.secondary)
            Divider().padding(.vertical, 6)
            Toggle("Pause history", isOn: $pauseHistory)
            Text("History (Go ▸ History, ⌘Y) lists the words you look up, by day. It keeps only the word, its dictionary, when, how often and how you reached it, never the entry, and never writes them to the system log. Paused: new lookups are not added.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 420, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Clear history…") { history.refreshSummary(); st.confirmClear = true }
                    .disabled(history.total == 0)
                if let batch = history.backups.first {
                    Button("Restore last cleared") { let n = history.restoreLast(); st.historyMessage = "Restored \(n) entr\(n == 1 ? "y" : "ies")." }
                        .help("Put back the \(batch.rows) entries cleared \(batch.clearedAt.formatted(date: .abbreviated, time: .shortened))")
                }
                Text(st.historyMessage.isEmpty ? (history.total == 0 ? "History is empty." : "\(history.total) entries.") : st.historyMessage)
                    .font(.caption).foregroundStyle(.secondary)
            }
            .confirmationDialog("Clear history?", isPresented: $st.confirmClear) {
                Button("Clear \(history.total) entries") {
                    let n = history.clearAll()
                    st.historyMessage = "Cleared \(n) entr\(n == 1 ? "y" : "ies"); kept in a backup you can restore."
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The entries move to a backup table in your page file, not deleted. “Restore last cleared” puts them back. Notes, cards and studied marks are not touched.")
            }
            Divider().padding(.vertical, 6)
            LabeledContent("Anki deck:") {
                TextField("Default", text: $st.ankiDeck).frame(width: 220)
                    .onSubmit { saveAnki() }
                    // Saved as you type: the next card and the next send use it, no relaunch.
                    .onChange(of: st.ankiDeck) { saveAnki() }
            }
            if let problem = AnkiConfig.loadProblem() {
                Text(problem).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Check Anki") { checkAnki() }
                Text(ankiCheck).font(.caption).foregroundStyle(.secondary).lineLimit(2).frame(width: 300, alignment: .leading)
            }
            Text("Cards are sent only on request. The default note type is Basic (Front and Back). To customize fields, edit ~/Library/Application Support/MacDict Community/anki.json.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 420, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 6)
            LabeledContent("Refined entries folder:") {
                TextField("Refined entries folder", text: $refinedFolder, prompt: Text("Default: …/MacDict Community/refined")).labelsHidden().frame(width: 260)
            }
            Text("Leave empty to use the default folder under Application Support. You can also choose a folder of your own refined JSON files.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 420, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Toggle("Rewrite new words automatically", isOn: $autoRewrite)
            Text("Optional. Refine sends excerpts from the available dictionaries to your enabled AI provider and saves a local rewrite. Leave this off to request rewrites manually.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 420, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 6)
            LabeledContent("AI reference:") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(st.aiProviders.order.enumerated()), id: \.element) { i, id in providerRow(id, index: i) }
                }
                .frame(width: 440, alignment: .leading)
            }
            Text("AI is off until you enable a provider. Enabled providers are tried in order. Asking a question sends your prompt and selected text. Background ratings and related-word suggestions can use enabled providers. For the direct API, supply a model ID and key.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 420, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Toggle("Show difficulty dots (AI estimate)", isOn: $showDifficulty)
            Text("For dots, AI receives the word, dictionary name, part of speech, sense IDs and any Oxford phrase headings or usage labels. Definitions and examples stay on this Mac.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 420, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize()
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
        .onChange(of: englishFirst) { onEnglishFirstChange(englishFirst) }
        .onAppear { st.refreshStatuses(); history.refreshSummary() }
        .onChange(of: reopenLastWord) {
            if !reopenLastWord { UserDefaults.standard.removeObject(forKey: Prefs.lastWord) }
        }
    }
}

@MainActor
final class SettingsState: ObservableObject {
    @Published var confirmClear = false
    @Published var historyMessage = ""
    @Published var ankiDeck = AnkiConfig.load().deck
    @Published var ankiCheck = ""
    @Published var aiKey = ""
    @Published var aiSetUp = AIKeyStore.isSetUp
    @Published var aiProviders = AIProviderSettings.load()
    @Published var statuses: [AIProviderID: AIProviderStatus] = [:]
    @Published var testResults: [AIProviderID: String] = [:]
    @Published var testing: Set<AIProviderID> = []
    /// Snapshots: show what's on disk, but start no sign-in check.
    static var checksSignIn = true
    private var signInTask: Task<Void, Never>?

    init() { refreshStatuses(checkSignIn: false) }

    /// Found / key / resting at once; "signed in" a moment later (`codex login status`, `claude auth status`; no quota).
    func refreshStatuses(checkSignIn: Bool = SettingsState.checksSignIn) {
        let s = aiProviders, hasKey = AIKeyStore.isSetUp
        var next: [AIProviderID: AIProviderStatus] = [:]
        for id in AIProviderID.allCases {
            var st = AIProviderCheck.status(id, settings: s, hasKey: hasKey)
            st.signedIn = statuses[id]?.path == st.path ? statuses[id]?.signedIn : nil
            next[id] = st
        }
        statuses = next
        guard checkSignIn else { return }
        signInTask?.cancel()
        signInTask = Task { @MainActor in
            for id in [AIProviderID.codex, .claude] {
                guard !s.disabled.contains(id), let path = self.statuses[id]?.path else { continue }
                let signed = await AIProviderCheck.signedIn(id, executable: URL(fileURLWithPath: path))
                guard !Task.isCancelled, self.statuses[id]?.path == path else { continue }
                self.statuses[id]?.signedIn = signed
            }
        }
    }

    func test(_ id: AIProviderID) {
        testing.insert(id)
        testResults[id] = nil
        let provider = aiProviders.provider(id, apiKey: id == .anthropicAPI ? AIKeyStore.key() : nil)
        Task { @MainActor in
            let r = await AIProviderCheck.test(provider)
            self.testResults[id] = r
            self.testing.remove(id)
            self.refreshStatuses(checkSignIn: false)
        }
    }
}
