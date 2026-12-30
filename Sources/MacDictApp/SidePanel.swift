import AppKit
import MacDictKit
import SwiftUI

/// A preview and a one-click export of the same local History rows.
struct TodayVocabularyBar: View {
    @ObservedObject var history: HistoryModel
    @State private var showingList = false
    @State private var copiedAt: Date?

    static func text(_ entries: [HistoryEntry]) -> String {
        entries.map { $0.headword.split(whereSeparator: \.isNewline).joined(separator: " ") }
            .joined(separator: "\n")
    }

    static func copy(_ entries: [HistoryEntry], to board: NSPasteboard) -> Bool {
        let words = text(entries)
        guard !words.isEmpty else { return false }
        board.clearContents()
        return board.setString(words, forType: .string)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                history.refreshTodayVocabulary()
                showingList.toggle()
            } label: {
                HStack(spacing: 5) {
                    Text("Today’s vocab").font(Theme.sans(13, .semibold))
                    Text("\(history.todayVocabulary.count)").monospacedDigit()
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
            }
            .help("Preview today’s recorded lookups")
            .popover(isPresented: $showingList, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Today’s vocab").font(Theme.sans(14, .semibold))
                        Spacer()
                        copyButton
                    }
                    if history.paused {
                        Text("History is paused. New lookups won’t appear here.").foregroundStyle(Theme.caution)
                    }
                    if !history.todayVocabulary.isEmpty {
                        ScrollView {
                            Text(verbatim: Self.text(history.todayVocabulary))
                                .font(Theme.sans(14)).lineSpacing(5).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: min(320, CGFloat(history.todayVocabulary.count) * 23 + 6))
                    } else if !history.paused {
                        Text("Look up a word to start today’s list.").foregroundStyle(Theme.muted)
                    }
                }
                .padding(16).frame(width: 290).background(Theme.white)
            }
            Spacer(minLength: 0)
            copyButton
        }
        .font(Theme.sans(12, .medium)).foregroundStyle(Theme.ink).buttonStyle(.plain)
        .padding(.horizontal, 20).padding(.vertical, 9)
        .background(Theme.panelBox)
        .onAppear { history.refreshTodayVocabulary() }
        .onChange(of: history.todayVocabulary) { copiedAt = nil }
        .task(id: copiedAt) {
            guard copiedAt != nil else { return }
            do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
            copiedAt = nil
        }
    }

    private var copyButton: some View {
        Button {
            history.refreshTodayVocabulary()
            if Self.copy(history.todayVocabulary, to: .general) { copiedAt = Date() }
        } label: {
            Label(copiedAt == nil ? "Copy list" : "Copied", systemImage: copiedAt == nil ? "doc.on.doc" : "checkmark")
                .foregroundStyle(history.todayVocabulary.isEmpty ? Theme.faint : copiedAt == nil ? Theme.accent : Theme.success)
        }
        .buttonStyle(.plain)
        .disabled(history.todayVocabulary.isEmpty)
        .help("Copy one word or phrase per line")
    }
}

/// "Your page" side panel: Notes (own words, web clippings) · Cards → Anki · Related words ·
/// Looked up from here · the small AI reference box. Nothing here saves without a button press.
struct SidePanel: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel

    init(model: ReaderModel) {
        self.model = model
        self.page = model.page
    }

    var body: some View {
        if let outcome = model.outcome, outcome.isEmpty {
            // No entry: nothing to attach notes or cards to.
            VStack(alignment: .leading, spacing: 8) {
                Text("Your page").font(Theme.sans(14, .semibold))
                Text("Pick a word to see your page.").font(Theme.sans(13)).foregroundStyle(Theme.muted)
                TodayVocabularyBar(history: model.history).padding(.horizontal, -20)
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.white)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            header
            // Leave the full panel height to the card editor on short windows.
            if page.tab != .notes || page.cardDraft == nil {
                TodayVocabularyBar(history: model.history)
            }
            Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let err = page.storeError {
                        Text(err).font(Theme.sans(12)).foregroundStyle(Theme.muted)
                    }
                    switch page.tab {
                    case .notes:
                        if page.cardDraft != nil {
                            CardEditor(page: page)
                        } else {
                            // Mockup order: Notes → Cards → Looked up from here (the thread back to the reading), then Related words.
                            NotesSection(page: page)
                            CardsSection(page: page)
                            lookedUpFromHere
                            RelatedSection(model: model, page: page)
                        }
                    case .refined:
                        if let r = page.refined { RefinedView(page: page, entry: r) } else { RefinedAbsentView(page: page) }
                    case .selfTest:
                        SelfTestView(model: model, page: page)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.automatic)
            // A short fade where the scrolling panel meets the pinned boxes, so a cut line reads as "more below".
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Theme.white.opacity(0), Theme.white], startPoint: .top, endPoint: .bottom)
                    .frame(height: 22).allowsHitTesting(false)
            }
            if page.tab == .notes, page.cardDraft != nil {
                // Pinned under the editor: Save is always in view, whatever the window height.
                Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
                CardEditorActions(page: page)
                    .padding(.horizontal, 20).padding(.vertical, 10)
            }
            if page.tab == .selfTest {
                // Self-test is the dictionary's own text only; the AI is one explicit link inside it, not a box.
                Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
                Text("Results go on the dots: a green ring means you've got it. Nothing else to fill in.")
                    .font(Theme.sans(13)).foregroundStyle(Theme.body3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 18)
            } else {
                // While a card is being written the AI box folds to one line (it may critique a finished card, never draft one).
                AIBox(model: model, page: page, compact: page.cardDraft != nil)
                    .padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 8)
            }
        }
        .background(Theme.white)
    }

    private var header: some View {
        HStack {
            // Narrow panel: just the word, rather than a cut "Your pa…".
            ViewThatFits(in: .horizontal) {
                Theme.mixed(page.headword.isEmpty ? "Your page" : "Your page · \(page.headword)", 14, .semibold).lineLimit(1).fixedSize()
                Theme.mixed(page.headword.isEmpty ? "Your page" : page.headword, 14, .semibold).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 4) {
                segment("Notes", .notes)
                // Always there, beside Notes: a word not refined yet shows a quiet "not refined yet".
                segment("Refined", .refined, dim: page.refined == nil)
                segment("Self-test", .selfTest, count: page.liveStudyMarks.count)
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.segmentTrack))
            .layoutPriority(1)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
    }

    /// `count`: a quiet number of senses marked studied ("Self-test 2", design/Phone), shown only when there are some.
    /// `dim`: Refined for a word with no refined entry reads quieter (still clickable: it says "not refined yet").
    private func segment(_ title: String, _ tab: PageModel.Tab, count: Int = 0, dim: Bool = false) -> some View {
        let on = page.tab == tab
        return Button { page.tab = tab } label: {
            (Text(title) + Text(count > 0 ? " \(count)" : "").foregroundStyle(Theme.faint))
                .font(Theme.sans(12, .medium)).foregroundStyle(on ? Theme.ink : (dim ? Theme.faint : Theme.muted))
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.white : .clear)
                    .shadow(color: .black.opacity(on ? 0.08 : 0), radius: 1, y: 1))
        }
        .buttonStyle(.plain)
    }

    /// 결함 › 흠 · 결점 · Web · “fault vs defect usage” (as in the mockup).
    private var lookedUpFromHere: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionCaption(text: "Looked up from here")
            let rows = model.lookedUpRows
            if rows.isEmpty {
                Text("Words you look up from this entry, and web searches you make from it, appear here.")
                    .font(Theme.sans(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rows, id: \.self) { row in
                        if let q = row.web {
                            HStack(spacing: 4) {
                                Text("Web ·").font(Theme.sans(14)).foregroundStyle(Theme.body3)
                                Button { model.reopenWebSearch(q) } label: {
                                    Theme.mixed("“\(q)”", 14).foregroundStyle(Theme.accent).lineLimit(1)
                                }.buttonStyle(.plain).help("Search the web again")
                            }
                        } else {
                            HStack(spacing: 5) {
                                ForEach(Array(row.chain.enumerated()), id: \.offset) { i, w in
                                    if i > 0 { Text("›").font(Theme.sans(14)).foregroundStyle(Theme.faint) }
                                    Button { model.lookUpFromEntry(w) } label: {
                                        Theme.mixed(w, 14).foregroundStyle(Theme.accent).lineLimit(1)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: Notes

struct NotesSection: View {
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionCaption(text: page.notes.isEmpty ? "Notes" : "Notes · \(page.notes.count)")
                Spacer()
                if page.noteDraft == nil {
                    smallButton("+ Note") { page.startNote(from: nil) }
                    smallButton("+ Web clipping") { page.startClipping() }
                }
            }
            if page.notes.isEmpty && page.noteDraft == nil {
                Text("Select text in the entry and choose Note to write in your own words, or keep a clipping from the web with its link.")
                    .font(Theme.sans(13)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            }
            ForEach(page.notes) { note in
                if page.noteDraft?.id == note.id { NoteEditor(page: page) } else { NoteRow(page: page, note: note) }
            }
            if let d = page.noteDraft, d.id == 0 { NoteEditor(page: page) }
        }
    }
}

struct NoteRow: View {
    @ObservedObject var page: PageModel
    let note: PageNote

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("on \(page.senseLabel(note.ref))" + (note.kind == .clip ? " · clipped from the web" : ""))
                    .font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
                if page.senseChanged(note.ref) { SenseChangedBadge() }
                Spacer()
                Menu {
                    Button("Edit") { page.edit(note) }
                    Button("Delete note") { page.deleteNote(note) }
                } label: { Text("···").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.faint) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            if note.kind == .clip {
                Theme.mixed("“\(note.body)”", 14).foregroundStyle(Theme.body2).italic()
                    .fixedSize(horizontal: false, vertical: true)
                Button { if let u = URL(string: note.sourceURL) { NSWorkspace.shared.open(u) } } label: {
                    Text(note.sourceLine).font(Theme.sans(12)).foregroundStyle(Theme.accent).lineLimit(1)
                }.buttonStyle(.plain)
            } else {
                Theme.mixed(note.body, 14).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panelBox))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { page.edit(note) }
    }
}

struct NoteEditor: View {
    @ObservedObject var page: PageModel

    var body: some View {
        if let draft = page.noteDraft {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(draft.id == 0 ? (draft.kind == .clip ? "New web clipping on" : "New note on") : "Edit note on")
                        .font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
                    if draft.extraRefs.isEmpty {
                        SensePicker(page: page, selected: page.sense(for: draft.ref)) { page.setNoteSense($0) }
                    } else {
                        // Note on both: the same note is kept on each sense the selection touched.
                        Text(page.noteTargets(draft)).font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent).lineLimit(1)
                    }
                    Spacer()
                }
                if !draft.quote.isEmpty {
                    Theme.mixed("“\(draft.quote)”", 12).foregroundStyle(Theme.muted).lineLimit(2)
                }
                if draft.kind == .clip {
                    field("Link (https://…)", text: binding(\.sourceURL))
                    field("Page title (optional)", text: binding(\.sourceTitle))
                }
                TextEditorBox(placeholder: draft.kind == .clip ? "The passage you are keeping" : "In your own words…",
                              text: binding(\.body), minHeight: 64)
                HStack {
                    Spacer()
                    Button("Cancel") { page.noteDraft = nil }.buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.muted)
                    PrimaryButton(title: "Save note", enabled: page.canSaveNote) { page.saveNote() }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.white))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.accent.opacity(0.45)))
        }
    }

    private func binding(_ key: WritableKeyPath<PageModel.NoteDraft, String>) -> Binding<String> {
        Binding(get: { page.noteDraft?[keyPath: key] ?? "" }, set: { page.noteDraft?[keyPath: key] = $0 })
    }
}

// MARK: Cards

struct CardsSection: View {
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionCaption(text: page.cards.isEmpty ? "Cards" : "Cards · \(page.cards.count)")
                Spacer()
                smallButton("+ Card") { page.startCard(from: nil) }
            }
            if page.cards.isEmpty {
                Text("Write a card for one sense, in your own words. Select a sense and choose Card; the dictionary's text stays beside you.")
                    .font(Theme.sans(13)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(page.cards.enumerated()), id: \.element.id) { i, card in
                        if i > 0 { Rectangle().fill(Theme.hairlineSoft).frame(height: 1) }
                        CardRow(page: page, card: card)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.white))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
                AnkiFooter(page: page)
            }
        }
    }
}

struct CardRow: View {
    @ObservedObject var page: PageModel
    let card: PageCard

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Theme.mixed(card.front, 14, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                Theme.mixed(card.definition, 12).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 6)
            if page.senseChanged(card.ref) { SenseChangedBadge() }
            if card.production {
                Text(card.recognition ? "2 ways" : "production").font(Theme.sans(11)).foregroundStyle(Theme.faint)
                    .help(card.recognition ? "Recognition (word → meaning) and production (meaning → word)" : "Production only: meaning → word")
            }
            StatusPill(status: card.status, error: card.lastError, edited: card.editedSinceSent)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { page.edit(card) }
        .contextMenu {
            Button("Edit card") { page.edit(card) }
            if card.status != .sent { Button("Send to Anki") { page.startSend([card]) }.disabled(page.isSending(card)) }
            if card.editedSinceSent { Button("Update in Anki") { page.startUpdate([card]) }.disabled(page.isSending(card)) }
            Button("Delete card") { page.deleteCard(card) }
        }
    }
}

struct StatusPill: View {
    let status: PageCard.Status
    var error = ""
    /// In Anki, but edited since it was sent.
    var edited = false

    var body: some View {
        let (text, fg, bg): (String, Color, Color) = switch status {
        case .sent where edited: ("edited since sent", Theme.accent, Theme.selectedRow)
        // A notice on a sent card (extra notes left in Anki from an earlier send): the tooltip says what to tidy.
        case .sent where !error.isEmpty: ("✓ in Anki · ⓘ", Theme.success, Theme.successBG)
        case .sent: ("✓ in Anki", Theme.success, Theme.successBG)
        case .waiting: ("waiting", Theme.body3, Theme.segmentTrack)
        case .failed: ("not sent", Theme.body3, Theme.segmentTrack)
        case .draft: ("new", Theme.accent, Theme.selectedRow)
        }
        Text(text).font(Theme.sans(11, .medium)).foregroundStyle(fg)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 10).fill(bg))
            .help(edited ? "Anki still has the earlier text. Update in Anki rewrites its note; reviews and scheduling stay." + (error.isEmpty ? "" : "\n\(error)") : error)
    }
}

/// "✓ 1 in Anki · 1 new   [Send to Anki]", or the waiting / failed state.
struct AnkiFooter: View {
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // One line when it fits; otherwise the summary above and the buttons below (never a 3-line squeeze).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    summaryText.font(Theme.sans(12)).lineLimit(1).fixedSize()
                    Spacer(minLength: 6)
                    buttons
                }
                VStack(alignment: .leading, spacing: 8) {
                    summaryText.font(Theme.sans(12)).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) { Spacer(minLength: 0); buttons }
                }
            }
            if page.editedCards.count > 0, page.anki != .sending {
                Text(page.editedCards.count == 1
                     ? "1 card was edited after it was sent; Anki still has the earlier text until you update it."
                     : "\(page.editedCards.count) cards were edited after they were sent; Anki still has the earlier text until you update them.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.body2).fixedSize(horizontal: false, vertical: true)
            }
            switch page.anki {
            case .waiting(let n, let running):
                // design/edge/Offline: calm and specific; the cards wait and go out by themselves.
                // Try now sits inside the card, a quiet text button beside Open Anki.
                StatusCard(icon: .anki, lead: StatusCopy.ankiLead(ankiRunning: running), text: StatusCopy.ankiBody(waiting: n, ankiRunning: running),
                           buttonTitle: !running && page.canOpenAnki ? "Open Anki" : nil, action: { page.openAnki() },
                           secondTitle: "Try now", secondAction: { Task { await page.retryWaiting() } }, compact: true, stacked: true)
            case .failed(let m):
                Text("Anki said: \(m)").font(Theme.sans(12)).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
            case .info(let m):
                Text(m).font(Theme.sans(12)).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
            case .updated(let n) where n > 0:
                Text("Updated \(cardsText(n, verb: false)) in Anki. Reviews and scheduling stay as they were.").font(Theme.sans(12)).foregroundStyle(Theme.success)
            case .sent(let n) where n > 0:
                Text("Sent \(cardsText(n, verb: false)) to \(page.ankiConfig.deck). Scheduling stays in Anki.").font(Theme.sans(12)).foregroundStyle(Theme.success)
            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if page.anki == .sending {
            ProgressView().controlSize(.small).scaleEffect(0.7)
        } else {
            // Secondary, as in the mockup: sending is explicit, never the loudest thing on the page.
            if page.editedCards.count > 0 {
                SecondaryButton(title: "Update in Anki", enabled: true) { page.updateEdited() }
                    .fixedSize()
                    .help("Rewrites the Anki notes of cards you edited after sending. Reviews and scheduling stay.")
            }
            // While the "Anki isn't open" card shows, its Try now is the way to send; no second Send button.
            if page.unsentCards.count > 0, !isWaiting { SecondaryButton(title: "Send to Anki", enabled: true) { page.sendUnsent() }.fixedSize() }
        }
    }

    private var isWaiting: Bool { if case .waiting = page.anki { return true } else { return false } }

    /// The summary with its "✓ N in Anki" part in green, medium weight (mockup: a small win), the rest neutral.
    private var summaryText: Text {
        let edited = page.editedCards.count
        let inAnki = page.sentCount - edited
        let rest = summary
        guard inAnki > 0 else { return Text(rest).foregroundColor(Theme.body3) }
        let win = Text("✓ \(inAnki) in Anki").foregroundColor(Theme.success).fontWeight(.medium)
        let tail = rest.hasPrefix("✓ ") ? String(rest.drop(while: { $0 != "·" && $0 != "\n" })) : ""
        return tail.isEmpty ? win : win + Text(" " + tail).foregroundColor(Theme.body3)
    }

    /// "✓ 1 in Anki · 2 waiting" — each status counted on its own, matching the row chips.
    private var summary: String {
        var parts: [String] = []
        let edited = page.editedCards.count
        if page.sentCount - edited > 0 { parts.append("✓ \(page.sentCount - edited) in Anki") }
        if edited > 0 { parts.append("\(edited) edited since sent") }
        let waiting = page.count(.waiting), failed = page.count(.failed), new = page.count(.draft)
        if waiting > 0 { parts.append("\(waiting) waiting") }
        if failed > 0 { parts.append("\(failed) not sent") }
        if new > 0 { parts.append("\(new) new") }
        return parts.joined(separator: " · ")
    }

    private func cardsText(_ n: Int, verb: Bool = true) -> String {
        let noun = n == 1 ? "1 card" : "\(n) cards"
        return verb ? noun + (n == 1 ? " is" : " are") : noun
    }
}

/// The card editor, beside the entry: the dictionary's words for the sense (and the refined entry, if
/// there is one) on top as reference; the owner writes the card below. No AI drafting.
struct CardEditor: View {
    @ObservedObject var page: PageModel

    var body: some View {
        if let d = page.cardDraft {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionCaption(text: d.id == 0 ? "New card" : "Edit card")
                    if let q = page.cardQueueText {
                        Text(q).font(Theme.sans(11)).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer()
                    SensePicker(page: page, selected: d.reference ?? page.sense(for: d.ref)) { page.setCardSense($0) }
                }
                reference(d)
                VStack(alignment: .leading, spacing: 10) {
                    labelled("Front") { field("nobility (N2)", text: binding(\.front)) }
                    labelled("Your definition") {
                        TextEditorBox(placeholder: "What it means, in your own words", text: binding(\.definition), minHeight: 54)
                    }
                    labelled("Context") {
                        TextEditorBox(placeholder: "The sentence where you met it", text: binding(\.context), minHeight: 40)
                    }
                    labelled("Source") { field("Book, article or link", text: binding(\.source)) }
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(isOn: boolBinding(\.recognition)) { Text("Recognition: word → meaning").font(Theme.sans(12)) }
                        Toggle(isOn: boolBinding(\.production)) { Text("Production: meaning and context → word (harder, sticks better)").font(Theme.sans(12)) }
                    }
                    .toggleStyle(.checkbox)
                    HStack(spacing: 6) {
                        Text("Deck").font(Theme.sans(12)).foregroundStyle(Theme.muted)
                        field("Default", text: binding(\.deck)).frame(maxWidth: 170)
                        Text("· \(page.ankiConfig.modelName)").font(Theme.sans(12)).foregroundStyle(Theme.faint)
                    }

                    if page.productionShowsWord {
                        Text("The context still shows “\(d.ref.headword)”, so the production side would give the answer away. Write ____ where the word goes.")
                            .font(Theme.sans(11)).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @Environment(\.panelIsNarrow) private var narrow
    /// The refined entry inside the reference box: folded to one line unless the owner opens it.
    private var refinedOpen: Bool { page.cardRefinedOpen }

    /// Open by default in a wide window, folded to one line in a narrow one (so Source, directions and Deck stay in view).
    private var referenceOpen: Bool { page.cardReferenceOpen ?? !narrow }

    @ViewBuilder
    private func reference(_ d: PageModel.CardDraft) -> some View {
        let sense = d.reference ?? page.sense(for: d.ref)
        let open = referenceOpen
        VStack(alignment: .leading, spacing: 8) {
            Button { page.cardReferenceOpen = !open } label: {
                HStack(spacing: 5) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted)
                        .frame(width: 10)
                    Text(open ? "The dictionary says (reference, not copied)" : "The dictionary says").font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
                        .lineLimit(1).fixedSize()
                    if !open, let s = sense {
                        Theme.mixed("\(s.printed). \(s.definition)", 12).foregroundStyle(Theme.body2).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Fold the dictionary's text" : "Show the dictionary's text for this sense")
            if open { referenceBody(d, sense: sense) }
        }
        .padding(.horizontal, 12).padding(.vertical, open ? 12 : 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panelBox))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
    }

    @ViewBuilder
    private func referenceBody(_ d: PageModel.CardDraft, sense: EntrySense?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if page.senseChanged(d.ref) {
                Text("This sense reads differently than when you wrote the card (the dictionary may have been updated). Pick the sense again above.")
                    .font(Theme.sans(11)).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
            }
            if let s = sense {
                Theme.mixed("\(s.printed). \(s.definition)", 13).foregroundStyle(Theme.body2).fixedSize(horizontal: false, vertical: true)
                if !s.example.isEmpty { Theme.mixed(s.example, 12).italic().foregroundStyle(Theme.muted).lineLimit(2) }
            } else {
                Text("Pick a sense above: one sense per card.").font(Theme.sans(12)).foregroundStyle(Theme.muted)
            }
            if let r = page.refined, page.dictionary != .english {
                // The refined display outline and original Korean–English anchors may differ.
                Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
                Text("Refined entry").font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
                Theme.mixed(r.sections.flatMap(\.senses).map { "\($0.displayNumber) \($0.gloss)" }.joined(separator: " · "), 12).foregroundStyle(Theme.body2)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let r = page.refined, let rs = r.sense(posLabel: sense.map { page.englishPOS($0.posLabel) }, number: sense?.number) {
                Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
                // Folded to one line by default, so the open box stays short and Deck stays in view at 1440×900.
                Button { page.cardRefinedOpen.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: refinedOpen ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted)
                            .frame(width: 10)
                        Text("Refined entry · sense \(rs.displayNumber)").font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                        if !refinedOpen { Theme.mixed(rs.gloss, 12).foregroundStyle(Theme.body2).lineLimit(1) }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(refinedOpen ? "Fold the refined entry" : "Show the refined entry for this sense")
                if refinedOpen {
                    Theme.mixed(rs.gloss + (rs.pattern.isEmpty ? "" : "  ·  \(rs.pattern)"), 13).foregroundStyle(Theme.body2)
                    if !rs.note.isEmpty { Theme.mixed(rs.note, 12).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                    if let ex = rs.examples.first { Theme.mixed("\(ex.en) — \(ex.ko)", 12).italic().foregroundStyle(Theme.muted).lineLimit(2) }
                }
            }
        }
    }

    private func labelled<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
            content()
        }
    }

    private func binding(_ key: WritableKeyPath<PageModel.CardDraft, String>) -> Binding<String> {
        Binding(get: { page.cardDraft?[keyPath: key] ?? "" }, set: { page.cardDraft?[keyPath: key] = $0 })
    }

    private func boolBinding(_ key: WritableKeyPath<PageModel.CardDraft, Bool>) -> Binding<Bool> {
        Binding(get: { page.cardDraft?[keyPath: key] ?? false }, set: { page.cardDraft?[keyPath: key] = $0 })
    }
}

/// "sense 2 ▾": the senses of the open entry, read from the page.
struct SensePicker: View {
    @ObservedObject var page: PageModel
    let selected: EntrySense?
    let onPick: (EntrySense?) -> Void

    var body: some View {
        Menu {
            Button("The whole entry") { onPick(nil) }
            ForEach(page.senses, id: \.self) { s in
                Button(PageModel.senseTitle(s, maxLength: 60)) { onPick(s) }
            }
        } label: {
            Text(selected.map { PageModel.senseTitle($0, maxLength: 24) } ?? "the whole entry")
                .font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent).lineLimit(1)
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
    }
}

// MARK: Related words

struct RelatedSection: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionCaption(text: "Related words")
                Spacer()
                if page.related != nil {
                    // Narrow panel: the short form instead of a cut "AI orde…".
                    ViewThatFits(in: .horizontal) {
                        Text(page.relatedNote).font(Theme.sans(11)).foregroundStyle(Theme.faint).lineLimit(1).fixedSize()
                        Text(page.relatedNoteShort).font(Theme.sans(11)).foregroundStyle(Theme.faint).lineLimit(1).fixedSize()
                        Text(page.relatedNoteShort).font(Theme.sans(11)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                    .help(page.relatedNote)
                }
            }
            if let r = page.related {
                if r.isEmpty {
                    Text("No related words in the dictionaries for this one.").font(Theme.sans(13)).foregroundStyle(Theme.muted)
                } else {
                    if RelatedWords.Group.allCases.contains(where: { r.items($0).contains(where: \.fromAI) }) {
                        // Said once for the section, not on every chip.
                        Text("Dashed words were added by the AI reference; the rest come from the dictionaries.")
                            .font(Theme.sans(11)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(RelatedWords.Group.allCases, id: \.self) { g in
                        let items = r.items(g)
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(g.title).font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
                                FlowRow(spacing: 6) {
                                    ForEach(items, id: \.self) { item in
                                        Button { model.lookUpFromEntry(item.word) } label: {
                                            Theme.mixed(item.word, 13)
                                                .foregroundStyle(item.fromAI ? Theme.muted : Theme.ink)
                                                .padding(.horizontal, 9).padding(.vertical, 4)
                                                // RoundedRectangle + strokeBorder: a stroked Capsule leaves stray hairlines at its ends.
                                                // AI-added words: no fill and a dashed outline, a quiet second cue besides the colour.
                                                .background(RoundedRectangle(cornerRadius: 13).fill(item.fromAI ? Theme.white : Theme.chipBG))
                                                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(item.fromAI ? Theme.faint : Theme.chipBorder,
                                                                                                         style: StrokeStyle(lineWidth: 1, dash: item.fromAI ? [3, 2] : [])))
                                                .padding(1)
                                                .drawingGroup()
                                        }
                                        .buttonStyle(.plain)
                                        .help(item.fromAI ? "Suggested by the AI reference" : "From the dictionary: \(item.why)")
                                    }
                                }
                            }
                        }
                    }
                }
            } else {
                Text("Looking in the dictionaries…").font(Theme.sans(13)).foregroundStyle(Theme.faint)
            }
        }
    }
}

// MARK: Refined

/// The Refined tab: local `refined/<word>.json`, read-only, beside the dictionary's untouched entry.
/// Per sense: pattern, the 1-to-1 gloss (or a phrase + its closest word and the meaning meant), the examples with
/// their source tags, and a folded "Translation choice" per example (the KE translation, alternatives, why).
struct RefinedView: View {
    @ObservedObject var page: PageModel
    let entry: RefinedEntry

    static func choiceKey(_ section: Int, _ sense: Int, _ example: Int) -> String { "\(section).\(sense).\(example)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Just the entry: no round, provenance or "reference only" notes. The rewrite state shows while one is
            // queued or running, and an automatic entry keeps its quiet Rewrite again.
            let topNote = LearningText.trimMeta(entry.topNote)
            if entry.isAuto || page.rewriteStatus != nil || !topNote.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if entry.isAuto || page.rewriteStatus != nil { RewritePanel(page: page, entry: entry) }
                    if !topNote.isEmpty {
                        Theme.mixed(topNote, 12).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            ForEach(Array(entry.sections.enumerated()), id: \.offset) { si, section in
                VStack(alignment: .leading, spacing: 16) {
                    SectionCaption(text: (section.pos.isEmpty ? "Senses" : section.pos) + (entry.sections.count > 1 && entry.sections.filter { $0.pos == section.pos }.count > 1 ? " \(section.homograph)" : ""))
                    // Offset ids: a file with a repeated sense number still shows every sense once.
                    ForEach(Array(section.senses.enumerated()), id: \.offset) { _, s in
                        senseView(s, section: section, si: si)
                            .padding(.leading, s.isSubsense ? 16 : 0)
                    }
                    if section.more.contains(where: { LearningText.moreLine($0, headword: entry.word) != nil }) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("More senses").font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
                            // The English phrase and its Korean; no source tags or sense numbers.
                            ForEach(Array(section.more.compactMap { LearningText.moreLine($0, headword: entry.word) }.enumerated()), id: \.offset) { _, m in
                                (Text("")
                                 + (m.label.isEmpty ? Text("") : Theme.mixed(m.label + "  ", 12, .medium).foregroundStyle(Theme.body2))
                                 + (m.register.isEmpty ? Text("") : Text(m.register + "  ").font(Theme.sans(10, .medium)).foregroundStyle(Theme.faint))
                                 + Theme.mixed(m.gloss, 12).foregroundStyle(Theme.body3))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func senseView(_ s: RefinedEntry.Sense, section: RefinedEntry.Section, si: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(s.displayNumber).font(Theme.sans(s.isSubsense ? 12 : 13, .semibold))
                    .foregroundStyle(Theme.muted).fixedSize()
                    .frame(minWidth: s.isSubsense ? 22 : 12, alignment: .leading)
                    .accessibilityLabel("Sense " + s.displayNumber)
                Theme.mixed(s.gloss, 15, .medium).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button { page.startCard(refinedPOS: section.pos, number: s.n) } label: {
                    Text("Card").font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .help("Write a card for this sense, with the dictionary and this refined sense beside you")
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    let pattern = LearningText.pattern(s.pattern, headword: entry.word), register = LearningText.register(s.register)
                    if !pattern.isEmpty { patternChip(pattern) }
                    if !register.isEmpty { tag(register) }
                }
                if s.isPhraseGloss {
                    // No 1-to-1 word: the gloss is a phrase; the closest single word and which of its meanings is meant.
                    (Text("Closest word ").font(Theme.sans(12)).foregroundStyle(Theme.muted)
                     + Theme.mixed(LearningText.trimMeta(s.closestWord), 13, .medium).foregroundStyle(Theme.body2)
                     + Text(s.meantMeaning.isEmpty ? "" : "  meant as ").font(Theme.sans(12)).foregroundStyle(Theme.muted)
                     + Theme.mixed(LearningText.trimMeta(s.meantMeaning), 12).foregroundStyle(Theme.body3))
                        .fixedSize(horizontal: false, vertical: true)
                        .help("No single Korean word maps 1-to-1 to this sense, so the gloss is a short phrase")
                }
                let note = LearningText.note(s.note)
                if !note.isEmpty {
                    Theme.mixed(note, 12).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(s.examples.enumerated()), id: \.offset) { i, raw in
                    if let ex = LearningText.example(raw) { exampleView(ex, key: Self.choiceKey(si, s.n, i)) }
                }
            }
            .padding(.leading, s.isSubsense ? 30 : 20)
        }
    }

    func exampleView(_ ex: RefinedEntry.Example, key: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(ex.en).font(Theme.serif(13)).italic().foregroundStyle(Theme.body2).fixedSize(horizontal: false, vertical: true)
            if !ex.ko.isEmpty { Theme.mixed(ex.ko, 12).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.top, 2)
    }

    /// "new translation · KE's not used · 1 other": KE's own translation is named apart from the other alternatives.
    func choiceSummary(_ ex: RefinedEntry.Example) -> String {
        var parts = [ex.koSourceLabel]
        if ex.keTranslation != nil && !ex.koSource.lowercased().hasPrefix("ke") { parts.append("KE's not used") }
        let others = ex.alternatives.filter { !$0.isKE }.count
        if others > 0 { parts.append("\(others) other\(others == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    func choiceBox(_ ex: RefinedEntry.Example) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            // The Korean used is printed right above the box: only where it came from here.
            VStack(alignment: .leading, spacing: 1) {
                Text("Used").font(Theme.sans(10, .semibold)).foregroundStyle(Theme.faint)
                Theme.mixed(ex.koSource.isEmpty ? "the translation above" : RefinedEntry.readerText(ex.koSource), 11)
                    .foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let ke = ex.keTranslation {
                choiceRow(ex.koSource.lowercased().hasPrefix("ke") ? "KE translation, as KE prints it" : "KE translation (not used)", ke.ko,
                          note: ke.rejectedBecause.isEmpty ? ke.source : ke.rejectedBecause)
            } else if ex.koSource.lowercased().hasPrefix("ke") {
                Text("KE translation: the one used above").font(Theme.sans(11)).foregroundStyle(Theme.muted)
            } else {
                Text("KE translation: none for this example").font(Theme.sans(11)).foregroundStyle(Theme.muted)
            }
            ForEach(Array(ex.alternatives.filter { !$0.isKE }.enumerated()), id: \.offset) { _, a in
                choiceRow("Alternative (not used)", a.ko, note: [a.source, a.rejectedBecause].filter { !$0.isEmpty }.joined(separator: " · "))
            }
            if !ex.why.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Why this example").font(Theme.sans(10, .semibold)).foregroundStyle(Theme.faint)
                    Theme.mixed(RefinedEntry.readerText(ex.why), 12).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panelBox))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.hairlineSoft))
    }

    private func choiceRow(_ title: String, _ ko: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(Theme.sans(10, .semibold)).foregroundStyle(Theme.faint)
            Theme.mixed(ko, 12).foregroundStyle(Theme.body2).fixedSize(horizontal: false, vertical: true)
            if !note.isEmpty { Theme.mixed(RefinedEntry.readerText(note), 11).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).help(note) }
        }
    }

    @ViewBuilder func sourceTag(_ ex: RefinedEntry.Example) -> some View {
        if ex.sourceTag.isEmpty {
            Text("round 1").font(Theme.sans(10)).foregroundStyle(Theme.faint).lineLimit(1).fixedSize()
                .help("Round 1 files don't record where each example came from")
        } else {
            tag(ex.sourceTag + (ex.enEdited ? " · edited" : "")).help(ex.source)
        }
    }

    func patternChip(_ pattern: String) -> some View {
        Theme.mixed(pattern, 11).foregroundStyle(Theme.body3)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.chipBG))
            .help("Pattern")
    }

    func tag(_ text: String, filled: Bool = false) -> some View {
        Text(text).font(Theme.sans(10, .medium)).foregroundStyle(filled ? Theme.bannerText : Theme.muted)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(filled ? Theme.selectedRow : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(filled ? Color.clear : Theme.chipBorder))
    }
}

/// The Refined tab for a word with no refined entry: quiet, one line and a hint. Never an error.
struct RefinedAbsentView: View {
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionCaption(text: "Refined entry")
            switch (page.dictionary, page.refinedAbsence) {
            case (.korean, _):
                Text("Refined entries cover English words.").font(Theme.sans(13)).foregroundStyle(Theme.body3)
                Text("The dictionary's entry is as it always is.").font(Theme.sans(12)).foregroundStyle(Theme.muted)
            case (_, _) where page.rewriteStatus != nil || page.rewriteAvailable && RewriteCoordinator.key(for: page.headword) != nil:
                if page.rewriteStatus == .pilotFileBroken {
                    Theme.mixed("\(page.headword) has a refined file that can't be read.", 13).foregroundStyle(Theme.body3)
                } else {
                    Theme.mixed("\(page.headword) is not refined yet.", 13).foregroundStyle(Theme.body3)
                }
                RewritePanel(page: page, entry: nil)
            case (_, .notRefinedYet(let count)):
                Theme.mixed("\(page.headword) is not refined yet.", 13).foregroundStyle(Theme.body3)
                Text(count > 0 ? "\(count) word\(count == 1 ? " is" : "s are") refined so far. The dictionary's entry is as it always is."
                               : "No refined entries yet. Use Refine to create one.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            case (_, .folderMissing(let path)):
                Text("Not refined yet: the refined folder isn't here.").font(Theme.sans(13)).foregroundStyle(Theme.body3)
                Text("\(path) · choose another folder in Settings or create a rewrite.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    .help("Open your local refined entries folder")
                settingsLink
            case (_, .noFolder):
                Text("Not refined yet.").font(Theme.sans(13)).foregroundStyle(Theme.body3)
                Text("Choose a local folder for refined entries in Settings.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    .help("Configure the refined entries folder in Settings")
                settingsLink
            }
        }
    }

    private var settingsLink: some View {
        Button("Settings") { NSApp.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil) }
            .buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent)
    }
}

// MARK: AI reference

struct AIBox: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel
    /// One line while a card is being written, so the editor and its Save stay in view.
    var compact = false

    var body: some View {
        // Not set up: one quiet line everywhere (the full sentence is the tooltip).
        if compact || page.ai == .notSetUp { compactBox } else { fullBox }
    }

    private var compactBox: some View {
        HStack(spacing: 6) {
            Text("AI reference").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.body3).lineLimit(1).fixedSize()
            Text(page.ai == .notSetUp ? "· not set up" : "· folded while you write the card").font(Theme.sans(11)).foregroundStyle(Theme.muted)
                .lineLimit(1).layoutPriority(1)
            if page.ai == .notSetUp {
                Button("Settings") { NSApp.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil) }
                    .buttonStyle(.plain).font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent).fixedSize()
            }
            Spacer(minLength: 6)
            ViewThatFits(in: .horizontal) {
                Text("optional · never saved on its own").font(Theme.sans(11)).foregroundStyle(Theme.faint).lineLimit(1).fixedSize()
                Text("optional").font(Theme.sans(11)).foregroundStyle(Theme.faint).lineLimit(1).fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .help(page.ai == .notSetUp ? "Not set up. Sign in to Codex or Claude Code (or add an API key) in Settings if you want it; everything else works without it." : "")
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panelBox))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline))
    }

    private var fullBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AI reference").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.body3)
                Spacer()
                Text("optional · never saved on its own").font(Theme.sans(11)).foregroundStyle(Theme.muted)
            }
            switch page.ai {
            case .notSetUp:
                Text("Not set up. Sign in to Codex or Claude Code (or add an API key) in Settings if you want it; everything else works without it.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            case .answered(let q, let a):
                VStack(alignment: .leading, spacing: 6) {
                    Text("“\(q)”").font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted).lineLimit(1)
                    ScrollView { Theme.mixed(a, 13).foregroundStyle(Theme.body2).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 140)
                    if let by = page.aiAttribution {
                        Text(by).font(Theme.sans(11)).foregroundStyle(Theme.faint).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 14) {
                        Button("Keep as note") { page.keepAnswerAsNote() }.buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent)
                        Button("Dismiss") { page.dismissAnswer() }.buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.muted)
                    }
                }
                askField
            case .error(let m):
                Text(m).font(Theme.sans(12)).foregroundStyle(Theme.muted)
                askField
            case .ready, .asking:
                if page.isOffline {
                    Text("Offline. The AI reference waits for internet; everything else works.")
                        .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                askField
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panelBox))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline))
    }

    private var askField: some View {
        HStack(spacing: 8) {
            TextField(model.aiSelection.map { "Ask about “\($0)”…" } ?? "Ask about the selection…", text: $page.aiQuestion)
                .textFieldStyle(.plain).font(Theme.sans(13))
                .onSubmit { page.ask(selection: model.aiSelection) }
            if case .asking = page.ai {
                ProgressView().controlSize(.small).scaleEffect(0.7)
            } else {
                Button { page.ask(selection: model.aiSelection) } label: {
                    Text("Ask").font(Theme.sans(12, .medium)).foregroundStyle(page.aiQuestion.isEmpty ? Theme.faint : Theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.fieldBorder))
                }.buttonStyle(.plain)
            }
        }
        .padding(.leading, 10).padding(6)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.white))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.chipBorder))
    }
}

/// Cancel · Save card · Save and send to Anki, pinned below the card editor.
struct CardEditorActions: View {
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Gwern's 5-minute rule as a prompt beside Save, never pre-ticked and never a gate.
            Toggle(isOn: Binding(get: { page.cardDraft?.willMeetAgain ?? false }, set: { page.cardDraft?.willMeetAgain = $0 })) {
                Text("Will I meet this again? If not, a note may be enough.").font(Theme.sans(12)).foregroundStyle(Theme.body3)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .toggleStyle(.checkbox)

            if page.draftIsInAnki {
                // One line in the pinned row (it used to sit under Deck and be cut by this row).
                Text("In Anki · Save and update rewrites its note; reviews and scheduling stay.")
                    .font(Theme.sans(11)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                    .help("This card is in Anki. Edits stay here until you choose Save and update Anki (or Update in Anki on the page); reviews and scheduling stay.")
            }
            // A narrow panel (small window) gets the short label instead of a wrapped one.
            ViewThatFits(in: .horizontal) {
                row(sendTitle: page.draftIsInAnki ? "Save and update Anki" : "Save and send to Anki")
                row(sendTitle: page.draftIsInAnki ? "Save and update" : "Save and send")
            }
        }

    }

    private func row(sendTitle: String) -> some View {
        HStack(spacing: 10) {
            Button("Cancel") { page.cancelCard() }.buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.muted)
            Spacer(minLength: 8)
            // Sending is the secondary action (mockup: Send to Anki is an outlined button); saving is the main one.
            SecondaryButton(title: sendTitle, enabled: page.canSaveCard && page.anki != .sending) { page.saveCardAndSend() }
                .fixedSize()
                .help(page.draftIsInAnki
                      ? "Saves the card, then rewrites its Anki note (reviews and scheduling stay)"
                      : "Saves the card, then sends it to Anki (\(page.ankiConfig.deck) · \(page.ankiConfig.modelName))")
            PrimaryButton(title: "Save card", enabled: page.canSaveCard) { page.saveCard() }
                .fixedSize()
        }
    }
}

/// The sense a note or card points at reads differently now (dictionary update).
struct SenseChangedBadge: View {
    var body: some View {
        Text("sense changed?").font(Theme.sans(10, .medium)).foregroundStyle(Theme.body3)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.segmentTrack))
            .help("The dictionary's text for this sense is different from when you wrote this (an update may have renumbered the senses). Edit it and pick the sense again.")
    }
}

// MARK: Small pieces

@MainActor
func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(title).font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent) }.buttonStyle(.plain)
}

func field(_ placeholder: String, text: Binding<String>) -> some View {
    TextField(placeholder, text: text)
        .textFieldStyle(.plain).font(Theme.sans(13))
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.white))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.fieldBorder))
}

struct TextEditorBox: View {
    let placeholder: String
    @Binding var text: String
    var minHeight: CGFloat = 50

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(Theme.sans(13)).scrollContentBackground(.hidden)
                .frame(minHeight: minHeight)
                .padding(.horizontal, 4).padding(.vertical, 4)
            if text.isEmpty {
                Text(placeholder).font(Theme.sans(13)).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 9).padding(.vertical, 4).allowsHitTesting(false)
            }
        }
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.white))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.fieldBorder))
    }
}

struct PrimaryButton: View {
    let title: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.sans(12, .medium)).foregroundStyle(Theme.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(enabled ? Theme.accent : Theme.faint))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// The mockup's outlined button (Send to Anki): white, 1 px #DCD8CE border, ink text.
struct SecondaryButton: View {
    let title: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.sans(12, .medium)).foregroundStyle(enabled ? Theme.ink : Theme.faint)
                .lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.white))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.fieldBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Your page is in its narrow width (small window): the card editor folds its reference box.
private struct PanelIsNarrowKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var panelIsNarrow: Bool {
        get { self[PanelIsNarrowKey.self] }
        set { self[PanelIsNarrowKey.self] = newValue }
    }
}

/// Wrapping row of chips.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += lineH + spacing; lineH = 0 }
            x += s.width + spacing; lineH = max(lineH, s.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(width, maxX), height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += lineH + spacing; lineH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; lineH = max(lineH, s.height)
        }
    }
}

// MARK: Self-test

/// Self-test (design/Practice): the marked senses one by one, the prompt from the entry, Reveal shows the
/// dictionary's own text, then Got it / Not yet. Positive tone: wins are celebrated, Not yet is neutral.
struct SelfTestView: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let t = page.selfTest, !t.items.isEmpty {
                Text("\(t.position) · straight from the dictionary text").font(Theme.sans(12, .medium)).foregroundStyle(Theme.muted)
                // A long run shows what's answered, the current sense and the next few; the rest fold into one line,
                // so the harder link and Mark a range stay in view.
                let shownUpcoming = 3
                ForEach(Array(t.items.enumerated()), id: \.element.anchor) { i, item in
                    if i == t.current, let s = page.sense(forAnchor: item.anchor) {
                        currentCard(item: item, sense: s)
                    } else if i > t.current + shownUpcoming {
                        EmptyView()
                    } else if let s = page.sense(forAnchor: item.anchor) {
                        row(item: item, sense: s, upcoming: i > t.current)
                    }
                }
                let folded = t.items.count - (t.current + shownUpcoming + 1)
                if !t.isDone && folded > 0 {
                    Text("+ \(folded) more covered").font(Theme.sans(12)).foregroundStyle(Theme.faint).padding(.leading, 4)
                }
                if t.isDone { doneCard(t) } else { harderLink }
                if case .answered(let q) = page.harder { harderBox(q) }
                if case .problem(let m) = page.harder {
                    Text("AI reference couldn't answer (\(m)). The test above needs nothing from it.")
                        .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                emptyState
            }
            staleMarks
            markRange
        }
    }

    /// Marks whose sense the dictionary now numbers or words differently: said plainly, kept out of the test.
    @ViewBuilder private var staleMarks: some View {
        let stale = page.staleStudyMarks
        if !stale.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(stale.count == 1 ? "One marked sense reads differently now (the dictionary changed), so it's left out of the test."
                     : "\(stale.count) marked senses read differently now (the dictionary changed), so they're left out of the test.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                ForEach(stale) { m in
                    HStack(spacing: 6) {
                        Text("Marked \(m.ref.tag.isEmpty ? "sense" : m.ref.tag)").font(Theme.sans(12)).foregroundStyle(Theme.body3)
                        Spacer(minLength: 4)
                        unmarkMenu(m)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panelBox))
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(page.senses.isEmpty ? "This entry has no numbered senses to test." : "Nothing marked studied in this entry yet.")
                .font(Theme.sans(14, .medium)).foregroundStyle(Theme.ink)
            Text("Select text in a sense and choose Mark studied, or mark a range below. Self-test then covers their definitions in the entry so you can recall them, then reveal.")
                .font(Theme.sans(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
    }

    /// "Sense 2 · noun", "Sense ③ · noun" (Korean), "Sense 3 · intransitive verb" (Korean–English 자동사 beside 타동사).
    private func title(_ s: EntrySense) -> String {
        let w = page.sectionWord(s)
        return w.isEmpty ? "Sense \(s.printed)" : "Sense \(s.printed) · \(w)"
    }

    /// The example under the prompt, with the dictionary's "∼" (its shorthand for the headword) written out.
    private func promptExample(_ s: EntrySense) -> String {
        let word = page.headword
        let t = s.example.replacingOccurrences(of: "∼", with: word).replacingOccurrences(of: "～", with: word)
            .replacingOccurrences(of: "~", with: word)
        return PageModel.shortGloss(t, maxLength: 90)
    }

    /// The prompt: the headword the sense belongs to (for a Korean headword in Korean–English, the Korean word).
    private var promptWord: String { page.headword }

    private func row(item: SelfTestSession.Item, sense s: EntrySense, upcoming: Bool) -> some View {
        HStack(spacing: 8) {
            // Answered senses show their (now revealed) definition; ones to come show only their number.
            if item.result != nil {
                Theme.mixed("\(title(s)) · \(PageModel.shortGloss(s.definition, maxLength: 26))", 14).foregroundStyle(Theme.ink).lineLimit(1)
            } else {
                Text(title(s)).font(Theme.sans(14)).foregroundStyle(upcoming ? Theme.body3 : Theme.ink).lineLimit(1)
            }
            Spacer(minLength: 6)
            switch item.result {
            case .gotIt: Text("✓ Got it").font(Theme.sans(13, .medium)).foregroundStyle(Theme.gotIt).fixedSize()
            case .notYet: Text("Next time").font(Theme.sans(13)).foregroundStyle(Theme.muted).fixedSize()
            case nil: Text("covered").font(Theme.sans(12)).foregroundStyle(Theme.faint).fixedSize()
            }
            if let mark = page.studyMarks.first(where: { $0.ref.anchor == item.anchor }) { unmarkMenu(mark) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.hairline))
        .opacity(item.result != nil ? 0.75 : 1)
    }

    private func currentCard(item: SelfTestSession.Item, sense s: EntrySense) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title(s)).font(Theme.sans(13)).foregroundStyle(Theme.muted)
                Spacer()
                if let mark = page.studyMarks.first(where: { $0.ref.anchor == item.anchor }) {
                    if mark.gotCount > 0 || mark.notYetCount > 0 {
                        Text(SelfTestCopy.history(gotCount: mark.gotCount, notYetCount: mark.notYetCount)).font(Theme.sans(11)).foregroundStyle(Theme.faint)
                    }
                    unmarkMenu(mark)
                }
            }
            Theme.mixed(promptWord, 17).foregroundStyle(Theme.ink)
            (Text("What does ") + Theme.mixed(page.headword, 14, .semibold) + Text(" mean here? Say it to yourself, then reveal."))
                .font(Theme.sans(14)).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
            if !s.example.isEmpty {
                Theme.mixed("as in: \(promptExample(s))", 13).italic().foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if item.revealed {
                VStack(alignment: .leading, spacing: 2) {
                    Text("DICTIONARY").font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
                    Text(s.definition.isEmpty ? "The dictionary shows this sense without a separate definition; it is uncovered in the entry." : s.definition)
                        .font(Theme.serif(15, for: s.definition)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.revealBox))
                HStack(spacing: 8) {
                    Button { page.answer(.gotIt) } label: {
                        Text("Got it").font(Theme.sans(14, .medium)).foregroundStyle(Theme.white)
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.gotIt))
                    }.buttonStyle(.plain)
                    Button { page.answer(.notYet) } label: {
                        Text("Not yet").font(Theme.sans(14, .medium)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.white))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.fieldBorder))
                    }.buttonStyle(.plain)
                }
            } else {
                Button { page.reveal() } label: {
                    Text("Reveal").font(Theme.sans(14, .medium)).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.white))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.accent.opacity(0.5)))
                }.buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent, lineWidth: 1.5))
    }

    private func doneCard(_ t: SelfTestSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if t.gotCount > 0 { Text("✓").font(Theme.sans(16, .semibold)).foregroundStyle(Theme.gotIt) }
                Text(SelfTestCopy.summary(got: t.gotCount, notYet: t.notYetCount)).font(Theme.sans(14, .medium)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                smallButton("Test again") { page.testAgain() }
                if t.notYetCount > 0 && t.gotCount > 0 { smallButton("Just the ones to come back to") { page.testAgain(onlyNotYet: true) } }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(t.gotCount > 0 ? Theme.successBG : Theme.panelBox))
    }

    /// "Want a harder one? Ask AI for a harder one": the only AI path here, and only on that press.
    @ViewBuilder private var harderLink: some View {
        if page.ai == .notSetUp {
            HStack(spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    Text("Want a harder one? AI reference · not set up").lineLimit(1).fixedSize()
                    Text("Harder one? AI not set up ·").lineLimit(1).fixedSize()
                }
                .font(Theme.sans(12)).foregroundStyle(Theme.faint)
                Button("Settings") { NSApp.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil) }
                    .buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent)
            }
            .help("Optional. Sign in to Codex or Claude Code (or add an API key) in Settings if you want it; Self-test works without it.")
        } else if page.harder == .asking {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small).scaleEffect(0.7)
                Text("Asking AI reference…").font(Theme.sans(13)).foregroundStyle(Theme.muted)
            }
        } else {
            Button { page.askHarder() } label: {
                (Text("Want a harder one? ").foregroundStyle(Theme.muted) + Text("Ask AI for a harder one").foregroundStyle(Theme.accent))
                    .font(Theme.sans(13))
            }
            .buttonStyle(.plain)
            .help("Sends the word, its part of speech and the sense number only (never the entry). Nothing is saved.")
        }
    }

    private func harderBox(_ q: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("AI reference").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.body3)
                Spacer()
                Text("not from the dictionary · not saved").font(Theme.sans(11)).foregroundStyle(Theme.muted)
            }
            Theme.mixed(q, 13).foregroundStyle(Theme.body2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if let by = page.harderAttribution {
                Text(by).font(Theme.sans(11)).foregroundStyle(Theme.faint).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Button("Dismiss") { page.dismissHarder() }.buttonStyle(.plain).font(Theme.sans(12, .medium)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panelBox))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline))
    }

    private func unmarkMenu(_ mark: StudyMark) -> some View {
        Menu {
            Button("Unmark studied") { page.unmark(mark) }
        } label: { Text("···").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.faint) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }

    /// Mark a range: "verb 1–14" → [Mark verb 1–14 studied].
    @ViewBuilder private var markRange: some View {
        if !page.senses.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionCaption(text: "Mark a range studied")
                HStack(spacing: 8) {
                    field(rangePlaceholder, text: $page.rangeText)
                        .onSubmit { submitRange() }
                    let r = page.parsedRange
                    PrimaryButton(title: r.map { "Mark \($0.label) studied" } ?? "Mark studied", enabled: r != nil) { submitRange() }
                        .fixedSize()
                }
                if !page.rangeText.trimmingCharacters(in: .whitespaces).isEmpty && page.parsedRange == nil {
                    Text("This entry has \(rangeSummary). Try “\(rangePlaceholder)”.").font(Theme.sans(12)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 4)
        }
    }

    private func submitRange() {
        if let msg = page.markRange() { model.showToast(msg) }
    }

    /// "noun 1–2", or the next senses not yet marked ("transitive verb 15–16").
    private var rangePlaceholder: String { page.rangeSuggestion }

    private var rangeSummary: String {
        page.rangeSections.map { s in
            let w = s.name.isEmpty ? "senses" : s.name
            return "\(w) \(s.rangeNumbers.first ?? 1)–\(s.rangeNumbers.last ?? 1)"
        }.joined(separator: ", ")
    }
}

// MARK: Auto-rewrite (A)

enum AutoNote {
    /// "Rewritten automatically by Codex. Auto entries are a first draft ..."
    static func line(_ e: RefinedEntry) -> String {
        guard let a = e.auto else { return "" }
        return "Rewritten automatically by \(a.providerName). This is a draft. Compare feedback is saved locally."
    }

    static func help(_ e: RefinedEntry) -> String {
        guard let a = e.auto else { return "" }
        return "auto · v\(a.version) · \(a.providerName) · \(a.rulesVersion) · \(a.created)"
    }
}

/// The calm state of a rewrite: queued or working (with elapsed time), resting until later, paused, or the one button that starts it.
struct RewritePanel: View {
    @ObservedObject var page: PageModel
    /// The auto entry on screen (Rewrite again), or nil when the word has no entry yet.
    let entry: RefinedEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch page.rewriteStatus {
            case .queued?:
                queued
            case .running?:
                working
            case .retryLater?, .needsRules?:
                if let s = page.rewriteStatus {
                    Text(RewriteCopy.later).font(Theme.sans(13)).foregroundStyle(Theme.body3)
                    Text(RewriteCopy.detail(s)).font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    if case .retryLater = s { link("Try now") { page.rewriteNow() } }
                }
            case .paused?:
                Text(RewriteCopy.paused).font(Theme.sans(13)).foregroundStyle(Theme.body3)
                Text(RewriteCopy.detail(.paused)).font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                link(entry == nil ? "Rewrite this word" : "Rewrite again") { page.rewriteNow() }
            case .pilotFileBroken?:
                Text(RewriteCopy.headline(.pilotFileBroken) ?? "").font(Theme.sans(13)).foregroundStyle(Theme.body3)
                Text(RewriteCopy.detail(.pilotFileBroken)).font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            default:
                if entry == nil {
                    if !page.autoRewriteOn {
                        Text("Automatic rewriting is off.").font(Theme.sans(12)).foregroundStyle(Theme.muted)
                        link("Rewrite this word") { page.rewriteNow() }
                    }
                } else if entry?.isAuto == true, page.rewriteAvailable {
                    link("Rewrite again") { page.rewriteNow() }
                }
            }
        }
    }

    /// "Starting…": asked for, not yet running; no spinner and no extra line.
    private var queued: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "clock").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Text(RewriteCopy.queued).font(Theme.sans(13)).foregroundStyle(Theme.body3)
            }
        }
    }

    private var working: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(RewriteCopy.working).font(Theme.sans(13)).foregroundStyle(Theme.body3)
                if let start = page.rewriteStartedAt {
                    // One tick a second; the number is the time since the work began, not since the word was opened.
                    TimelineView(.periodic(from: start, by: 1)) { ctx in
                        Text(RewriteCopy.elapsed(ctx.date.timeIntervalSince(start)))
                            .font(Theme.sans(12).monospacedDigit()).foregroundStyle(Theme.muted)
                            .accessibilityLabel("Elapsed \(RewriteCopy.elapsed(ctx.date.timeIntervalSince(start)))")
                    }
                }
            }
            if let s = page.rewriteStatus {
                if case .running(let st) = s {
                    ProgressView(value: st.progress).progressViewStyle(.linear).tint(Theme.accent).frame(maxWidth: 260)
                }
                Text(RewriteCopy.detail(s)).font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            if page.rewriteFollowUp {
                Text(RewriteCopy.followUp).font(Theme.sans(12)).foregroundStyle(Theme.muted)
            }
        }
    }

    private func link(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent) }
            .buttonStyle(.plain)
    }
}
