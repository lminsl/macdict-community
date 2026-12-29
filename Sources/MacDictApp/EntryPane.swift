import MacDictKit
import SwiftUI

/// Middle column: banner · caption + homonym switcher · the dictionary's own entry · selection bar.
struct EntryPane: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel

    init(model: ReaderModel) {
        self.model = model
        self.page = model.page
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let outcome = model.outcome {
                if outcome.isEmpty {
                    NoEntryView(model: model, outcome: outcome)
                } else if let item = model.selectedItem, let record = model.selectedRecord {
                    entry(item: item, record: record, outcome: outcome)
                }
            } else {
                EmptyStateView()
            }
            VStack(spacing: 8) {
                if let prompt = model.loopPrompt { LoopToast(model: model, prompt: prompt) }
                if let toast = model.toast { InfoToast(text: toast) }
            }
            .padding(.horizontal, 64)
            .padding(.bottom, 20)
        }
    }

    /// Room kept free under the entry while a toast or the loop prompt shows, so they never cover its text.
    private var bottomReserve: CGFloat {
        if model.loopPrompt != nil { return 84 }
        return model.toast != nil ? 60 : 0
    }

    private func entry(item: ResultItem, record: DictionaryRecord, outcome: LookupOutcome) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StatusCards(model: model, page: page)
            // A phrase found inside its host entry says so in its own header (also after Show whole entry).
            if let f = model.activePhrase, let typed = f.typed {
                // "make up for" framed as make up: the banner names the section; the typed phrase is only mentioned.
                BannerView(resolution: model.banner ?? Resolution(query: typed, headword: f.phrase, kind: .form, offersExactSearch: false),
                           parts: PhraseFinder.partialBanner(lemma: f.phrase, host: f.host, typed: model.outcome?.query ?? typed)) { model.searchExactly() }
                    .padding(.bottom, 14)
            } else if let banner = model.banner, !(model.phraseFocus != nil && banner.kind == .form) {
                BannerView(resolution: banner) { model.searchExactly() }
                    .padding(.bottom, 14)
            }
            if outcome.request.exactOnly {
                // Same one-line banner as the redirect it undoes, with the way back on the right.
                HStack(spacing: 10) {
                    (Theme.mixed("Exact search for ", 13) + Theme.mixed("“\(outcome.query)”", 13, .semibold) + Theme.mixed(".", 13))
                        .foregroundStyle(Theme.bannerText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Show all results") { model.backToDefaultDictionaries() }
                        .buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.selectedRow))
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.bottom, 14)
            }
            // One line at every width: the long caption, a shorter one, or just the dictionary name.
            ViewThatFits(in: .horizontal) {
                caption(item.dictionary.displayName, "· entry shown exactly as the dictionary renders it")
                caption(item.dictionary.displayName, "· as the dictionary renders it")
                caption(item.dictionary.displayName, nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if page.tab == .selfTest, page.studyOverlay.testing {
                let n = page.selfTest?.items.count ?? 0
                Text("Self-test covers the definitions of the \(n == 1 ? "sense" : "\(n) senses") you marked. Recall it, then reveal.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.85)
                    .padding(.top, 4)
            }
            if let f = model.phraseFocus { PhraseHeader(model: model, focus: f, hostSenses: page.hostSenseCount).padding(.top, 10) }
            if page.isLongEntry, model.activePhrase == nil, let marker = page.markerText {
                LongEntryMarker(model: model, page: page, marker: phraseMarker(marker)).padding(.top, 8)
            }
            if !model.homonyms.isEmpty && model.activePhrase == nil {
                HomonymSwitcher(items: model.homonyms, selectedRecord: item.recordIndex,
                                stubRecords: Set(model.homonyms.map(\.recordIndex).filter { LookupEngine.isCrossReferenceStub(outcome.records[$0]) })) { model.select($0) }
                    .padding(.top, 10)
            }
            EntryWebView(
                html: record.html,
                documentID: "\(outcome.query)|\(outcome.request.exactOnly)|\(item.dictionary.rawValue)|\(item.recordIndex)|\(record.entryHeadword)",
                posElementIndex: item.posElementIndex,
                clearSelectionToken: model.clearSelectionToken,
                onSelection: { model.updateSelection($0) },
                onDictionaryLink: { href, title, text in model.followDictionaryLink(href: href, title: title, text: text) },
                onLoaded: { model.entryDidLoad() },
                onSenses: { report in model.page.entrySenses(report) },
                phraseIndex: model.activePhrase?.section.index,
                phraseHighlight: model.phraseFocus.flatMap { $0.expanded ? $0.section.index : nil },
                onTopSense: { pos, n in model.page.topSense(pos: pos, number: n) },
                command: model.webCommand,
                study: page.studyOverlay,
                onReveal: { pos, n in model.page.revealFromEntry(pos: pos, number: n) }
            )
            .frame(maxWidth: 760, maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, 14)
            .overlay(alignment: .topLeading) {
                GeometryReader { geo in
                    if let s = model.selection {
                        let compact = SelectionBarLayout.isCompact(columnWidth: geo.size.width)
                        let place = SelectionBarLayout.placement(for: s.rect, in: geo.size, barWidth: model.selectionBarWidth, topInset: 14,
                                                                 headerBottom: s.headerBottom, blockBottom: s.blockBottom)
                        SelectionBar(model: model, selection: s, compact: compact, tight: place.tight)
                            .fixedSize()
                            .background(GeometryReader { g in Color.clear.preference(key: SelectionBarWidthKey.self, value: g.size.width) })

                            .offset(place.offset)
                    }
                }
                .onPreferenceChange(SelectionBarWidthKey.self) { w in
                    Task { @MainActor in if w > 0, abs(model.selectionBarWidth - w) > 0.5 { model.selectionBarWidth = w } }
                }
            }
            if let f = model.activePhrase, !f.section.siblings.isEmpty {
                PhraseSiblings(model: model, focus: f).padding(.top, 10).padding(.bottom, 14)
            }
            // Room kept under everything in the column (the entry and the phrase links) while a toast shows.
            Color.clear.frame(height: bottomReserve)
                .animation(.easeOut(duration: 0.15), value: bottomReserve)
        }
        .padding(.top, 28)
        .padding(.leading, 64)
        .padding(.trailing, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// In the whole entry after a phrase: its block's marker names the phrase too ("phrases and idioms · give up").
    private func phraseMarker(_ marker: String) -> String {
        guard let f = model.phraseFocus, f.expanded, marker == f.section.blockTitle.lowercased() else { return marker }
        return "\(marker) · \(f.phrase)"
    }

    private func caption(_ name: String, _ note: String?) -> some View {
        HStack(spacing: 6) {
            Text(name).font(Theme.sans(12, .medium)).foregroundStyle(Theme.body3)
            if let note { Text(note).font(Theme.sans(12)).foregroundStyle(Theme.muted) }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

struct SelectionBarWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

enum SelectionBarLayout {
    static let barHeight: CGFloat = 38
    /// Full labels need about this much room; narrower entry columns get the compact bar.
    static let estimatedWidth: CGFloat = 490

    static func isCompact(columnWidth: CGFloat) -> Bool { columnWidth < estimatedWidth + 20 }

    /// Bar sits just above the selection (covering the line above, never the selected line or the
    /// one being read below it), clamped inside the entry column; only when there is no room above
    /// inside the entry (selection on the first visible line) does it go below the selection.
    /// When the line above is the headword block (headword + pronunciation), the bar goes below the
    /// selection instead, so it never hides the pronunciation.
    /// When it goes below, it sits under the selection's whole line block (the rest of a wrapped
    /// sense stays readable), unless that block is very tall.
    /// Height of the slim bar used in the gap between the headword block and a selection on the
    /// first sense line (fault › 결함): there the full bar fits neither above (it would hide the
    /// pronunciation) nor below (it would hide the first example line).
    static let tightHeight: CGFloat = 30

    static func placement(for rect: CGRect, in size: CGSize, barWidth: CGFloat = estimatedWidth, topInset: CGFloat,
                          headerBottom: CGFloat? = nil, blockBottom: CGFloat? = nil) -> (offset: CGSize, tight: Bool) {
        let regular = offset(for: rect, in: size, barWidth: barWidth, topInset: topInset, headerBottom: headerBottom, blockBottom: blockBottom)
        guard let hb = headerBottom, rect.minY >= hb - 1, regular.height > topInset + rect.minY else { return (regular, false) }
        // The full bar was pushed below. A slim bar may still fit between the headword block and the selection.
        let gap = rect.minY - hb
        guard gap >= tightHeight + 2 else { return (regular, false) }
        return (CGSize(width: regular.width, height: topInset + rect.minY - tightHeight - 1), true)
    }

    static func offset(for rect: CGRect, in size: CGSize, barWidth: CGFloat = estimatedWidth, topInset: CGFloat,
                       headerBottom: CGFloat? = nil, blockBottom: CGFloat? = nil) -> CGSize {
        var x = rect.minX - 10
        x = min(max(0, x), max(0, size.width - barWidth))
        let above = rect.minY - barHeight - 6
        var fitsAbove = above >= 0
        if let hb = headerBottom, rect.minY >= hb - 1, above < hb { fitsAbove = false }
        var below = rect.maxY
        if let bb = blockBottom, bb > below, bb - below <= 90 { below = bb }
        let y = fitsAbove ? topInset + above : topInset + below + 8
        return CGSize(width: x, height: y)
    }
}

struct BannerView: View {
    let resolution: Resolution
    /// Text in place of the resolution's own (a longer phrase framed by a shorter section).
    var parts: (lead: String, headword: String, tail: String)? = nil
    let onExact: () -> Void

    var body: some View {
        let p = parts ?? resolution.bannerParts
        HStack(spacing: 10) {
            (Theme.mixed(p.lead, 13) + Theme.mixed(p.headword, 13, .semibold) + Theme.mixed(p.tail, 13))
                .foregroundStyle(Theme.bannerText)
                .frame(maxWidth: .infinity, alignment: .leading)
            if resolution.offersExactSearch {
                Button("Search “\(resolution.query)” exactly", action: onExact)
                    .buttonStyle(.plain)
                    .font(Theme.sans(12, .medium))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.selectedRow))
        .frame(maxWidth: 760, alignment: .leading)
    }
}

/// bear¹ · carry, endure | bear² · the animal   +2 more
/// At most three chips (the open one always among them); the rest, and cross-reference stubs
/// (모르다² “⇒ 마르다”), sit in a "more" menu. The row scrolls instead of widening the column, so a
/// word with many homonyms (들었다, 차다) never pushes the rail or Your page out of the window.
struct HomonymSwitcher: View {
    let items: [ResultItem]
    let selectedRecord: Int
    var stubRecords: Set<Int> = []
    let onSelect: (ResultItem) -> Void

    static let maxChips = 3

    /// (chips, overflow) for `items`, with at most `limit` chips.
    static func split(_ items: [ResultItem], selectedRecord: Int, stubRecords: Set<Int>, limit: Int = maxChips) -> ([ResultItem], [ResultItem]) {
        let real = items.filter { !stubRecords.contains($0.recordIndex) || $0.recordIndex == selectedRecord }
        var chips = Array(real.prefix(limit))
        if !chips.contains(where: { $0.recordIndex == selectedRecord }), let selected = items.first(where: { $0.recordIndex == selectedRecord }) {
            chips = Array(chips.prefix(limit - 1)) + [selected]
        }
        let shown = Set(chips.map(\.id))
        return (chips, items.filter { !shown.contains($0.id) })
    }

    var body: some View {
        // The widest row that fits the column: 3 chips, then 2, then 1, the rest under "more".
        // As a last resort the 1-chip row scrolls; the column itself is never widened.
        // Before dropping to one chip, glosses get shorter, then go, so the other homonym stays visible.
        ViewThatFits(in: .horizontal) {
            row(limit: 3)
            row(limit: 2)
            row(limit: 2, glossLength: 7)
            row(limit: 2, glossLength: 0)
            ScrollView(.horizontal, showsIndicators: false) { row(limit: 1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(limit: Int, glossLength: Int = 12) -> some View {
        let (chips, overflow) = Self.split(items, selectedRecord: selectedRecord, stubRecords: stubRecords, limit: limit)
        return HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(chips) { item in
                    let selected = item.recordIndex == selectedRecord
                    Button { onSelect(item) } label: {
                        Theme.mixed(Self.label(for: item, glossLength: glossLength), 12, .medium)
                            .foregroundStyle(selected ? Theme.ink : Theme.muted)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Theme.white : .clear)
                                .shadow(color: .black.opacity(selected ? 0.08 : 0), radius: 1, y: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.segmentTrack))
            if !overflow.isEmpty {
                Menu {
                    ForEach(overflow) { item in
                        Button(Self.label(for: item)) { onSelect(item) }
                    }
                } label: {
                    Text("+\(overflow.count) more").font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("\(overflow.count) more homonyms")
            }
        }
        .fixedSize()
    }

    /// "먹다² · 입에 넣고…", or with hanja when the dictionary has no number ("하자 瑕疵 · ＝ 흠").
    static func label(for item: ResultItem, glossLength: Int = 12) -> String {
        var head = item.headwordWithSuperscript
        if item.homonymNumber == nil, let h = item.hanja { head += " \(h)" }
        let gloss = glossLength > 0 ? shortGloss(item.gloss, length: glossLength) : ""
        return gloss.isEmpty ? head : "\(head) · \(gloss)"
    }

    /// First comma-separated term, about `length` characters.
    static func shortGloss(_ gloss: String, length: Int = 12) -> String {
        var g = gloss.split(separator: ",").first.map(String.init) ?? gloss
        g = g.trimmingCharacters(in: CharacterSet(charactersIn: "… ").union(.whitespaces))
        guard g.count > length else { return g }
        let cut = g.prefix(length)
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= 5 {
            return String(cut[..<space]) + "…"
        }
        return String(cut) + "…"
    }
}

/// Look up · Search web · Note · Card · Mark studied | Ask AI
/// In a narrow entry column (the 1100-wide minimum window) the labels shorten:
/// Look up · Web · Note · Card · Studied | AI.
struct SelectionBar: View {
    @ObservedObject var model: ReaderModel
    let selection: EntrySelection
    var compact = false
    /// Slim variant for the narrow gap under the headword (SelectionBarLayout.placement).
    var tight = false

    var mode: SelectionMode { SelectionMode.of(text: selection.text, senseCount: selection.senses.count, inExample: selection.inExample) }

    var body: some View {
        let text = selection.text
        let single = TextNormalization.lookupQuery(fromSelection: text) ?? text
        let korean = TextHelpers.containsHangul(single) && single.count <= (compact ? 4 : 12)
        HStack(spacing: compact ? 1 : 2) {
            switch mode {
            case .acrossSenses(let n):
                // A span across senses: each action works per sense.
                Text("\(n) senses").font(Theme.sans(compact ? 12 : 13)).foregroundStyle(Theme.barMuted)
                    .padding(.horizontal, compact ? 8 : 11)
                barButton(SelectionMode.noteLabel(n), active: true) { model.noteOnSelectedSenses() }
                barButton(SelectionMode.cardsLabel(n)) { model.cardsForSelectedSenses() }
                barButton(compact ? "Studied" : SelectionMode.markLabel(n)) { model.markStudiedFromSelection() }
            case .example:
                // An example sentence: a card that keeps it as context.
                barButton(compact ? "Card + example" : "Card with this example", active: true) { model.cardFromSelection() }
                barButton("Note") { model.noteFromSelection() }
                barButton(compact ? "Web" : "Search web") { model.searchWeb(single) }
            case .word:
                // One word: Look up first.
                barButton(korean ? "Look up \(single)" : "Look up", active: true) { model.lookUpFromEntry(text) }
                barButton(compact ? "Web" : "Search web") { model.searchWeb(single) }
                barButton("Note") { model.noteFromSelection() }
                barButton(selection.inExample && !compact ? "Card with example" : "Card") { model.cardFromSelection() }
                barButton(compact ? "Studied" : "Mark studied") { model.markStudiedFromSelection() }
                divider
                barButton(compact ? "AI" : "Ask AI", muted: true) { model.askAIFromSelection() }
            case .span:
                barButton("Note", active: true) { model.noteFromSelection() }
                barButton("Card") { model.cardFromSelection() }
                barButton(compact ? "Studied" : "Mark studied") { model.markStudiedFromSelection() }
                barButton(compact ? "Web" : "Search web") { model.searchWeb(single) }
                barButton("Look up") { model.lookUpFromEntry(text) }
                divider
                barButton(compact ? "AI" : "Ask AI", muted: true) { model.askAIFromSelection() }
            }
        }
        .padding(tight ? 2 : 4)
        .background(RoundedRectangle(cornerRadius: tight ? 8 : 10).fill(Theme.barBackground).shadow(color: .black.opacity(0.18), radius: 10, y: 6))
        .frame(height: tight ? SelectionBarLayout.tightHeight : SelectionBarLayout.barHeight)
    }

    private var divider: some View {
        Rectangle().fill(Theme.barDivider).frame(width: 1).padding(.vertical, 6).padding(.horizontal, 2)
    }

    private func barButton(_ title: String, active: Bool = false, muted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Theme.mixed(title, compact ? 12 : 13, muted ? .regular : .medium)
                .foregroundStyle(muted ? Theme.barMuted : Theme.white)
                .lineLimit(1)
                .padding(.horizontal, compact ? 8 : 11).padding(.vertical, tight ? 5 : 7)
                .background(RoundedRectangle(cornerRadius: 7).fill(active ? Theme.barActive : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct LoopToast: View {
    @ObservedObject var model: ReaderModel
    let prompt: LoopPrompt

    var body: some View {
        HStack(spacing: 12) {
            (Theme.mixed(prompt.query, 14) + Text(" is already in your trail.").font(Theme.sans(14)))
                .foregroundStyle(Theme.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.jumpBack() } label: {
                Text("Jump back").font(Theme.sans(13, .medium)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.white))
            }.buttonStyle(.plain)
            Button { model.openAgain() } label: {
                Text("Open again").font(Theme.sans(13, .medium)).foregroundStyle(Theme.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.barDivider))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.barBackground))
        .frame(maxWidth: 640)
        .accessibilityElement(children: .contain)
    }
}

struct InfoToast: View {
    let text: String
    var body: some View {
        Text(text)
            .font(Theme.sans(13)).foregroundStyle(Theme.body2)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.white))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.chipBorder))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 4)
    }
}

/// "No entry for “serendipty”" · Did you mean · Search web · Starts with “serend…”
struct NoEntryView: View {
    @ObservedObject var model: ReaderModel
    let outcome: LookupOutcome

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusCards(model: model, page: model.page)
            if let off = dictionaryOffCause {
                // The word isn't missing: the dictionary that has it can't be read. Say that, calmly.
                (Text("“").font(Theme.serif(22, .semibold)) + Text(outcome.query).font(Theme.serif(22, .semibold, for: outcome.query))
                 + Text("” needs the \(off).").font(Theme.serif(22, .semibold)))
                    .padding(.top, 12)
                Text("It opens here as soon as that dictionary is on. Meanwhile:").font(Theme.sans(13)).foregroundStyle(Theme.muted)
            } else {
                (Text("No entry for “").font(Theme.serif(22, .semibold)) + Text(outcome.query).font(Theme.serif(22, .semibold, for: outcome.query)) + Text("”").font(Theme.serif(22, .semibold)))
                    .padding(.top, 12)
            }
            if dictionaryOffCause != nil {
                EmptyView()
            } else if !outcome.suggestions.isEmpty {
                Text("Did you mean").font(Theme.sans(13)).foregroundStyle(Theme.muted)
                HStack(spacing: 8) {
                    ForEach(Array(outcome.suggestions.enumerated()), id: \.offset) { i, word in
                        Button { model.lookUpFromEntry(word) } label: {
                            Text(word)
                                .font(Theme.word(14, i == 0 ? .medium : .regular, for: word))
                                .foregroundStyle(Theme.ink)
                                .padding(.horizontal, 14).frame(height: 34)
                                // Same construction as the outline buttons below; a Capsule here left
                                // stray vertical hairlines beside each chip in the rendered window.
                                .background(RoundedRectangle(cornerRadius: 17).fill(i == 0 ? Theme.selectedRow : Theme.white))
                                .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(i == 0 ? Color.clear : Theme.fieldBorder, lineWidth: 1))
                                .contentShape(RoundedRectangle(cornerRadius: 17))
                                .padding(1)
                                .drawingGroup()
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if !outcome.searched.isEmpty {
                Text("No close matches in \(outcome.searched.map(\.displayName).joined(separator: " or ")).")
                    .font(Theme.sans(13)).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 8) {
                if outcome.routing == .korean && outcome.request.dictionaries == nil {
                    outlineButton("Open in Korean–English") { model.openInKoreanEnglish() }
                }
                outlineButton("Search web") { model.searchWeb(outcome.query) }
                if let stem = outcome.startsWithStem {
                    outlineButton("Starts with “\(stem)…”") { model.showStartsWithForStem() }
                }
            }
            .padding(.top, 6)
            if let words = model.noEntryStartsWith {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(words, id: \.self) { word in
                        Button { model.lookUpFromEntry(word) } label: {
                            Text(word).font(Theme.word(14, for: word)).foregroundStyle(Theme.body2).padding(.vertical, 4)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
            }
            Spacer()
        }
        .padding(.top, 40).padding(.leading, 64).padding(.trailing, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// "Korean dictionary" when every dictionary this lookup reads is turned off on this Mac (so "No entry" would be untrue).
    private var dictionaryOffCause: String? {
        let off = model.dictionariesOff
        guard !off.isEmpty, outcome.searched.allSatisfy({ off.contains($0) }) else { return nil }
        let names = off.map { d -> String in
            switch d {
            case .korean: "Korean dictionary"
            case .koreanEnglish: "Korean–English dictionary"
            case .english: "English dictionary"
            }
        }
        return names.joined(separator: " and the ")
    }

    private func outlineButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Theme.mixed(title, 13, .medium).foregroundStyle(Theme.ink)
                .padding(.horizontal, 12).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.white))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.fieldBorder))
        }
        .buttonStyle(.plain)
    }
}

struct EmptyStateView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Look up a word").font(Theme.serif(22, .semibold))
            Text("English words open in Korean–English and English. Korean words open in the Korean dictionary.")
                .font(Theme.sans(13)).foregroundStyle(Theme.muted)
        }
        .padding(.top, 40).padding(.leading, 64).padding(.trailing, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: M4 · status cards, phrases, long entries

/// Calm, specific status (design/edge/Offline): what is off and what still works. Never red.
struct StatusCard: View {
    enum Icon { case anki, offline, dictionary, clock }
    let icon: Icon
    let lead: String
    let text: String
    var buttonTitle: String? = nil
    var action: (() -> Void)? = nil
    var secondTitle: String? = nil
    var secondAction: (() -> Void)? = nil
    var compact = false
    /// Narrow columns (Your page): the buttons go on their own row under the text.
    var stacked = false

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) { iconView; message }
                    HStack(spacing: 12) { Spacer(minLength: 0); buttons }
                }
            } else {
                HStack(spacing: 12) { iconView; message; buttons }
            }
        }
        .padding(.horizontal, compact ? 14 : 16).padding(.vertical, compact ? 10 : 14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.white))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.hairline))
        .accessibilityElement(children: .combine)
    }

    private var iconView: some View {
        Image(systemName: symbol).font(.system(size: compact ? 15 : 17, weight: .medium)).foregroundStyle(tint)
            .frame(width: 20)
            .accessibilityHidden(true)
    }

    private var message: some View {
        (Text(lead).fontWeight(.semibold) + Text(" " + text))
            .font(Theme.sans(compact ? 13 : 14)).foregroundStyle(Theme.ink).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var buttons: some View {
            if let secondTitle, let secondAction {
                Button(secondTitle, action: secondAction).buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent).fixedSize()
            }
            if let buttonTitle, let action {
                Button(action: action) {
                    Text(buttonTitle).font(Theme.sans(12, .medium)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).frame(height: compact ? 30 : 34)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.white))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.fieldBorder))
                }
                .buttonStyle(.plain).fixedSize()
            }
    }

    private var symbol: String {
        switch icon {
        case .anki: "rectangle.stack"
        case .offline: "wifi.slash"
        case .dictionary: "book.closed"
        case .clock: "clock"
        }
    }

    private var tint: Color {
        switch icon {
        case .anki: Theme.accent
        case .dictionary: Theme.caution
        default: Theme.muted
        }
    }
}

/// Offline · a dictionary turned off · stale difficulty dots, above the entry.
struct StatusCards: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel

    var body: some View {
        let off = model.dictionariesOff
        let stale = page.difficultyStaleNotice
        if model.isOffline || !off.isEmpty || stale {
            VStack(alignment: .leading, spacing: 8) {
                if model.isOffline {
                    StatusCard(icon: .offline, lead: StatusCopy.offlineLead, text: StatusCopy.offlineBody, compact: true)
                        .accessibilityIdentifier("status-offline")
                }
                ForEach(off, id: \.self) { d in
                    StatusCard(icon: .dictionary, lead: StatusCopy.dictionaryOffLead(d), text: StatusCopy.dictionaryOffBody,
                               buttonTitle: "Open settings", action: { model.openDictionarySettings() }, compact: true)
                }
                if stale {
                    StatusCard(icon: .clock, lead: StatusCopy.staleDotsLead,
                               text: model.isOffline ? StatusCopy.staleDotsBody + " " + StatusCopy.staleDotsOffline : StatusCopy.staleDotsBody,
                               buttonTitle: model.isOffline ? nil : "Refresh",
                               action: { page.refreshDifficulty() }, compact: true)
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.bottom, 14)
        }
    }
}

/// "Part of give (verb) › Phrasal verbs" and "▸ give · verb · 18 senses above. Show whole entry" (design/edge/Phrases).
struct PhraseHeader: View {
    @ObservedObject var model: ReaderModel
    let focus: PhraseFocus
    let hostSenses: Int

    var body: some View {
        if focus.expanded {
            HStack(spacing: 6) {
                Theme.mixed("Whole entry for \(focus.host).", 12).foregroundStyle(Theme.muted)
                Button { model.focusPhraseAgain() } label: { Theme.mixed("Back to \(focus.phrase)", 12, .medium).foregroundStyle(Theme.accent) }
                    .buttonStyle(.plain)
                if let b = model.banner, b.kind == .form, b.offersExactSearch {
                    Text("·").font(Theme.sans(12)).foregroundStyle(Theme.faint)
                    Button { model.searchExactly() } label: { Theme.mixed("Search “\(b.query)” exactly", 12).foregroundStyle(Theme.accent) }
                        .buttonStyle(.plain)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    Text("Part of ").font(Theme.sans(12)).foregroundStyle(Theme.muted)
                    Button { model.showWholeEntry() } label: { Theme.mixed(focus.host, 12).foregroundStyle(Theme.accent) }.buttonStyle(.plain)
                    Text((focus.hostPOS.isEmpty ? "" : " (\(focus.hostPOS))") + " › \(focus.section.blockTitle)").font(Theme.sans(12)).foregroundStyle(Theme.muted)
                    // The "Found … in the entry for give" banner is folded in here: its one action sits on this row.
                    // (A longer phrase framed by a shorter section has its own banner with that action.)
                    if focus.typed == nil, let b = model.banner, b.kind == .form, b.offersExactSearch {
                        Text("  ·  ").font(Theme.sans(12)).foregroundStyle(Theme.faint)
                        Button { model.searchExactly() } label: { Theme.mixed("Search “\(b.query)” exactly", 12).foregroundStyle(Theme.accent) }
                            .buttonStyle(.plain)
                    }
                }
                .lineLimit(1)
                Button { model.showWholeEntry() } label: {
                    Theme.mixed(foldLabel, 13).foregroundStyle(Theme.body3).lineLimit(1)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.white))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.fieldBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
                .buttonStyle(.plain)
                .help("The rest of the entry is folded back. Notes, cards and Self-test attach to \(focus.phrase).")
            }
        }
    }

    private var foldLabel: String {
        var parts = ["▸ \(focus.host)"]
        if !focus.hostPOS.isEmpty { parts.append(focus.hostPOS) }
        if hostSenses > 0 { parts.append(hostSenses == 1 ? "1 sense above" : "\(hostSenses) senses above") }
        return parts.joined(separator: " · ") + ". Show whole entry"
    }
}

/// "Other phrasal verbs in give: give in · give out · give away".
struct PhraseSiblings: View {
    @ObservedObject var model: ReaderModel
    let focus: PhraseFocus

    var body: some View {
        let title = focus.section.blockTitle == "Phrasal verbs" ? "Other phrasal verbs" : "Other phrases"
        HStack(spacing: 4) {
            Theme.mixed("\(title) in \(focus.host):", 13).foregroundStyle(Theme.body3).fixedSize()
            ForEach(Array(focus.section.siblings.prefix(4).enumerated()), id: \.offset) { i, w in
                if i > 0 { Text("·").font(Theme.sans(13)).foregroundStyle(Theme.faint) }
                Button { model.lookUpFromEntry(w) } label: { Theme.mixed(w, 13).foregroundStyle(Theme.accent).lineLimit(1) }
                    .buttonStyle(.plain)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: 760, alignment: .leading)
    }
}

/// "verb · sense 14 of 28   [Mark verb 1–14 studied]" over a very long entry (design/edge/LongEntry).
struct LongEntryMarker: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel
    let marker: String

    var body: some View {
        HStack(spacing: 10) {
            Text(marker).font(Theme.sans(12, .medium)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                .accessibilityIdentifier("sense-marker")
            Spacer(minLength: 8)
            if let r = page.upToRange, r.to >= r.from {
                SecondaryButton(title: "Mark \(r.label) studied", enabled: page.store != nil) { model.markUpToCurrent() }
                    .fixedSize()
                    .help("Marks the senses you've read so far; Self-test then covers them.")
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
    }
}
