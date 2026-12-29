import AppKit
import MacDictKit
import SwiftUI

// C · Compare mode, a screen for learning the word. By default (Review off): the rewrite as the wide
// main column, and beside it only the Korean–English sense(s) the selected sense comes from (the whole entry on request).
// Compare ▸ Review brings the review tools back: navigator, verdicts, feedback, the original in an equal column.

// MARK: Layout

/// Compare in the window: (with Review, the navigator) · columns · (Your page, if asked for). History is the top bar's dropdown.
struct CompareLayout: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var review: ReviewModel

    var body: some View {
        HStack(spacing: 0) {
            if review.reviewOn {
                ReviewNavigatorView(review: review).frame(width: ContentView.railWidth)
                Rectangle().fill(Theme.hairlineSoft).frame(width: 1)
            }
            CompareView(model: model, review: review, page: model.page)
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            if review.showPage {
                Rectangle().fill(Theme.hairline).frame(width: 1)
                SidePanel(model: model)
                    .frame(width: 320)
                    .environment(\.panelIsNarrow, true)
            }
        }
    }
}

struct CompareView: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var review: ReviewModel
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
            if let outcome = model.outcome, !outcome.isEmpty {
                GeometryReader { g in
                    if review.reviewOn { reviewColumns(outcome, width: g.size.width) } else { learningColumns(outcome, width: g.size.width) }
                }
            } else {
                VStack(spacing: 8) {
                    Spacer()
                    Text(review.reviewOn ? "Pick a word in the list to compare it." : "Look up a word, or pick one from History.")
                        .font(Theme.sans(14)).foregroundStyle(Theme.muted)
                    if review.reviewOn { Text("j and k move between words.").font(Theme.sans(12)).foregroundStyle(Theme.faint) }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Review: the original and the rewrite in equal columns (| NOAD).
    private func reviewColumns(_ outcome: LookupOutcome, width: CGFloat) -> some View {
        let columns = review.showNOAD ? 3 : 2
        let colW = (width - CGFloat(columns - 1)) / CGFloat(columns)
        return HStack(spacing: 0) {
            KEColumn(model: model, review: review, outcome: outcome).frame(width: colW)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            RefinedColumn(model: model, review: review, page: page).frame(width: colW)
            if review.showNOAD {
                Rectangle().fill(Theme.hairline).frame(width: 1)
                NOADColumn(model: model, outcome: outcome).frame(width: colW)
            }
        }
    }

    /// Learning: the rewrite wide, the Korean–English sense(s) narrow beside it (half when the whole entry is open) (| NOAD).
    private func learningColumns(_ outcome: LookupOutcome, width: CGFloat) -> some View {
        let lines = CGFloat(review.showNOAD ? 2 : 1)
        let side: CGFloat = review.showNOAD ? 0.27 : (review.keExpanded ? 0.5 : 0.36)
        let keW = (width * side).rounded()
        let noadW = review.showNOAD ? keW : 0
        let mainW = width - keW - noadW - lines
        return HStack(spacing: 0) {
            RefinedColumn(model: model, review: review, page: page).frame(width: mainW)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            KEColumn(model: model, review: review, outcome: outcome, learning: true).frame(width: keW)
            if review.showNOAD {
                Rectangle().fill(Theme.hairline).frame(width: 1)
                NOADColumn(model: model, outcome: outcome).frame(width: noadW)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Text("Compare").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            toggle("NOAD", on: review.showNOAD, help: "A column with the English dictionary's entry") { review.showNOAD.toggle() }
            toggle("Your page", on: review.showPage, help: "Notes, cards and Self-test beside the columns") { review.showPage.toggle() }
            toggle("Review", on: review.reviewOn, help: "Review tools for the rewrite: the word list, Approve / Needs work, feedback") { review.reviewOn.toggle() }
        }
        .padding(.horizontal, 20)
        .frame(height: 38)
        .background(Theme.panelBox)
    }

    private func toggle(_ title: String, on: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.sans(12, .medium)).foregroundStyle(on ? Theme.bannerText : Theme.muted)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.selectedRow : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? Color.clear : Theme.chipBorder))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: The original

/// The Korean–English entry. In Review: the whole entry as the dictionary renders it. In learning: only the sense(s) the
/// selected refined sense maps from (the dictionary's own HTML of those senses, nothing changed), or the whole entry on request.
/// The whole entry stays loaded underneath either way: it reports the senses the line-up needs and the pronunciation.
struct KEColumn: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var review: ReviewModel
    let outcome: LookupOutcome
    var learning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let item = model.compareKEItem {
                let record = outcome.record(for: item)
                let whole = !learning || review.keExpanded
                HStack(spacing: 8) {
                    Text(item.dictionary.displayName).font(Theme.sans(12, .medium)).foregroundStyle(Theme.body3).lineLimit(1)
                    Spacer(minLength: 4)
                    if learning {
                        Button { review.keExpanded.toggle() } label: {
                            Text(review.keExpanded ? "This sense only" : "Whole entry").font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                        .help(review.keExpanded ? "Show only the sense the selected meaning comes from" : "Show the whole Korean–English entry")
                    }
                }
                .frame(height: 22).padding(.bottom, 8)
                let homs = outcome.homonyms(of: item)
                if whole, !homs.isEmpty {
                    HomonymSwitcher(items: homs, selectedRecord: item.recordIndex,
                                    stubRecords: Set(homs.map(\.recordIndex).filter { LookupEngine.isCrossReferenceStub(outcome.records[$0]) })) { review.leftRecordIndex = $0.recordIndex }
                        .padding(.bottom, 8)
                }
                ZStack(alignment: .topLeading) {
                    EntryWebView(
                        html: record.html,
                        documentID: "cmp-ke|\(outcome.query)|\(item.dictionary.rawValue)|\(item.recordIndex)|\(record.entryHeadword)",
                        posElementIndex: nil,
                        clearSelectionToken: 0,
                        onSelection: { _ in },
                        onDictionaryLink: { href, title, text in model.followDictionaryLink(href: href, title: title, text: text) },
                        onLoaded: { model.entryDidLoad(); review.entryLoaded() },
                        onSenses: { report in
                            review.pronunciationReported(report.pronunciation)
                            review.keSensesReported(report.senses, homonym: model.compareKEHomonym)
                        },
                        compare: review.outline,
                        onCompareClick: { pos, n in review.keClicked(pos: pos, n: n) },
                        onCompareHTML: { review.keFragmentsReported($0) }
                    )
                    // Folded: kept loaded (it reports the senses and the pronunciation) but out of sight.
                    .frame(maxWidth: .infinity, maxHeight: whole ? .infinity : 1)
                    .opacity(whole ? 1 : 0)
                    .allowsHitTesting(whole)
                    if !whole { focus(record.html, item: item) }
                }
            } else {
                Text("This word has no Korean–English entry.").font(Theme.sans(13)).foregroundStyle(Theme.muted)
                Spacer()
            }
        }
        .padding(.top, 16).padding(.leading, learning ? 20 : 28).padding(.trailing, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(learning ? Theme.paper : Color.clear)
    }

    @ViewBuilder private func focus(_ html: String, item: ResultItem) -> some View {
        if !review.keFocus.isEmpty {
            EntryWebView(
                html: Self.fragmentDocument(html, review.keFocus),
                documentID: "cmp-ke-focus|\(outcome.query)|\(item.recordIndex)|\(review.keFocus.map(\.key).joined(separator: ","))",
                posElementIndex: nil,
                clearSelectionToken: 0,
                onSelection: { _ in },
                onDictionaryLink: { href, title, text in model.followDictionaryLink(href: href, title: title, text: text) },
                onLoaded: {}
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(review.selectedSenseID == nil ? "Click a sense to see where it comes from in the Korean–English entry."
                                                   : "This sense has no matching sense in the Korean–English entry.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.paper)
        }
    }

    /// The entry's own head (its stylesheet) with only the given senses, each under its part of speech, as the dictionary
    /// marks them up (`.entry` › `.gramb.x_xd0` › `.ps` + the sense's own HTML). The text and the styles are the dictionary's.
    static func fragmentDocument(_ html: String, _ parts: [ReviewModel.KEFragment]) -> String {
        let head = html.range(of: "<body").map { String(html[..<$0.lowerBound]) } ?? "<html><head></head>"
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        let body = parts.map { p in
            "<span class=\"gramb x_xd0\">" + (p.label.isEmpty ? "" : "<span class=\"ps x_xdh x_rr\">\(esc(p.label))</span>") + p.html + "</span>"
        }.joined()
        return head + "<body><div class=\"entry\">" + body + "</div></body></html>"
    }
}

struct NOADColumn: View {
    @ObservedObject var model: ReaderModel
    let outcome: LookupOutcome

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let item = model.compareNOADItem {
                let record = outcome.record(for: item)
                Text(item.dictionary.displayName).font(Theme.sans(12, .medium)).foregroundStyle(Theme.body3)
                    .lineLimit(1).frame(height: 22, alignment: .leading).padding(.bottom, 8)
                EntryWebView(
                    html: record.html,
                    documentID: "cmp-noad|\(outcome.query)|\(item.dictionary.rawValue)|\(item.recordIndex)|\(record.entryHeadword)",
                    posElementIndex: item.posElementIndex,
                    clearSelectionToken: 0,
                    onSelection: { _ in },
                    onDictionaryLink: { _, _, _ in },
                    onLoaded: {}
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("This word has no English dictionary entry.").font(Theme.sans(13)).foregroundStyle(Theme.muted)
                Spacer()
            }
        }
        .padding(.top, 16).padding(.leading, 20).padding(.trailing, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: The rewrite

/// The rewrite, set like the Korean–English entry (KEStyle): headword line with the pronunciation, boxed part of speech, `1.` senses with the pattern and gloss first, `▸` examples with their Korean below.
struct RefinedColumn: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var review: ReviewModel
    @ObservedObject var page: PageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            caption.padding(.bottom, 8)
            Group {
                if let ctx = review.context { content(ctx) } else { absent }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.top, 16).padding(.leading, 28).padding(.trailing, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var caption: some View {
        HStack(spacing: 6) {
            Text("Refined").font(Theme.sans(12, .medium)).foregroundStyle(Theme.body3).fixedSize()
            Spacer(minLength: 6)
            if review.reviewOn, let ctx = review.context { VerdictButtons(review: review, ctx: ctx) }
        }
        .frame(height: 22)
    }

    private var absent: some View {
        VStack(alignment: .leading, spacing: 8) {
            KEStyle.serif(review.word.isEmpty ? "This word" : review.word, KEStyle.headwordSize, .medium).foregroundStyle(KEStyle.text)
                .padding(.bottom, 4)
            Theme.mixed("\(review.word.isEmpty ? "This word" : review.word) is not refined yet.", 13).foregroundStyle(Theme.body3)
            if page.rewriteStatus == nil, !(page.rewriteAvailable && RewriteCoordinator.key(for: review.word) != nil) {
                Text("The original entry is available alongside locally saved rewrites.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                RewritePanel(page: page, entry: nil)
            }
        }
        .padding(.horizontal, 32).padding(.top, 24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func content(_ ctx: ReviewContext) -> some View {
        let rv = RefinedView(page: page, entry: ctx.entry)
        let homographs = Set(ctx.entry.sections.map(\.homograph))
        let numbered = homographs.count > 1
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    EntryHeader(review: review, ctx: ctx, homograph: numbered ? ctx.entry.sections.first?.homograph : nil)
                    // Only while a rewrite is queued or running: no notes about how the entry was made.
                    if page.rewriteStatus != nil {
                        RewritePanel(page: page, entry: ctx.entry).padding(.bottom, 0.6 * KEStyle.em)
                    }
                    ForEach(Array(ctx.entry.sections.enumerated()), id: \.offset) { si, section in
                        VStack(alignment: .leading, spacing: 0) {
                            // Another homograph is another entry in Korean–English: its own headword line ("lie 2").
                            if numbered, si > 0, ctx.entry.sections[si - 1].homograph != section.homograph {
                                KEHeadwordLine(word: ctx.entry.word, homograph: section.homograph)
                                    .padding(.top, 2 * KEStyle.em).padding(.bottom, 0.6 * KEStyle.em)
                            }
                            KEStyle.posBox(section.pos.isEmpty ? "senses" : section.pos)
                                .padding(.leading, 0.2 * KEStyle.em).padding(.top, 0.3 * KEStyle.em).padding(.bottom, 0.5 * KEStyle.em)
                            VStack(alignment: .leading, spacing: KEStyle.em) {
                                ForEach(Array(section.senses.enumerated()), id: \.offset) { _, s in
                                    SenseCard(model: model, review: review, rv: rv, ctx: ctx, section: section, si: si, sense: s)
                                        .padding(.leading, s.isSubsense ? KEStyle.em * 1.3 : 0)
                                        .id(ctx.entry.senseID(section, s))
                                }
                                if section.more.contains(where: { LearningText.moreLine($0, headword: ctx.entry.word) != nil }) { moreSenses(section, word: ctx.entry.word) }
                            }
                            .padding(.leading, KEStyle.em)
                        }
                        .padding(.bottom, 2 * KEStyle.em)
                    }
                    if review.reviewOn { EntryComment(review: review).padding(.bottom, 14) }
                    if let note = review.exportNote { Text(note).font(Theme.sans(11)).foregroundStyle(Theme.caution) }
                }
                .padding(.leading, 32).padding(.trailing, 24).padding(.top, 24).padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .onChange(of: review.scrollTarget) { _, t in
                if let t { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(t.id, anchor: .top) } }
            }
        }
    }

    /// Senses the rewrite only lists: in the entry's own small type, under the numbered ones.
    private func moreSenses(_ section: RefinedEntry.Section, word: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("More senses").font(Theme.sans(11, .medium)).foregroundStyle(KEStyle.secondary)
            // Every item as {English phrase, Korean}: source tags, sense numbers and pipeline notes are left out.
            ForEach(Array(section.more.compactMap { LearningText.moreLine($0, headword: word) }.enumerated()), id: \.offset) { _, m in
                (Text("")
                 + (m.label.isEmpty ? Text("") : KEStyle.serif(m.label + "  ", 13, .medium).foregroundStyle(KEStyle.text))
                 + (m.register.isEmpty ? Text("") : KEStyle.serif("《" + m.register + "》 ", 13).foregroundStyle(KEStyle.secondary))
                 + KEStyle.serif(m.gloss, 13).foregroundStyle(KEStyle.text))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, KEStyle.em)
    }
}

/// KE's headword line: the word at 158% in the serif, weight 500, with the homograph number after it ("lie 2").
struct KEHeadwordLine: View {
    let word: String
    var homograph: Int?
    var body: some View {
        (KEStyle.serif(word, KEStyle.headwordSize, .medium)
         + KEStyle.serif(homograph.map { " \($0)" } ?? "", KEStyle.headwordSize, .medium))
            .foregroundStyle(KEStyle.text)
    }
}

/// The headword line with the pronunciation as the Korean–English entry prints it (`| əténd |`) and a speak button, the
/// entry's note, and (Review only) what changed since the last review.
struct EntryHeader: View {
    @ObservedObject var review: ReviewModel
    let ctx: ReviewContext
    var homograph: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                KEHeadwordLine(word: ctx.entry.word, homograph: homograph)
                if !review.kePronunciation.isEmpty {
                    KEStyle.serif("| " + review.kePronunciation + " |", KEStyle.em * 1.2).foregroundStyle(KEStyle.secondary)
                        .lineLimit(1)
                }
                Button { Speaker.say(ctx.entry.word) } label: {
                    Image(systemName: "speaker.wave.2").font(.system(size: 13)).foregroundStyle(KEStyle.secondary)
                }
                .buttonStyle(.plain)
                .help("Say it (US English)")
                .accessibilityLabel("Say \(ctx.entry.word)")
                Spacer(minLength: 0)
            }
            if !LearningText.trimMeta(ctx.entry.topNote).isEmpty {
                KEStyle.serif(LearningText.trimMeta(ctx.entry.topNote), 13).foregroundStyle(KEStyle.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if review.reviewOn {
                if ctx.updatedSinceReview { updatedCard }
                ForEach(Array(ctx.entry.entryResponses.enumerated()), id: \.offset) { _, r in
                    ResponseLine(text: r, label: "About your note on the whole entry")
                }
            }
        }
        .padding(.bottom, 0.6 * KEStyle.em)
    }

    private var updatedCard: some View {
        let n = ctx.diff?.changedCount ?? 0
        return VStack(alignment: .leading, spacing: 2) {
            Text("Updated since your review").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.bannerText)
            Text(n == 0 ? "The file has been rewritten\(ctx.lastReviewed.map { " since \(Self.date($0))" } ?? ""). Nothing in the senses moved."
                        : "\(n) sense\(n == 1 ? "" : "s") changed\(ctx.lastReviewed.map { " since \(Self.date($0))" } ?? ""). What changed is marked on each sense.")
                .font(Theme.sans(12)).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
            if let d = ctx.diff, !d.removed.isEmpty {
                Text("No longer in the rewrite: " + d.removed.keys.sorted().joined(separator: ", ")).font(Theme.sans(11)).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.selectedRow))
    }

    static func date(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.dateFormat = "d MMM"
        return f.string(from: d)
    }
}

/// Approve / Needs work, in the column's caption line (Review only).
struct VerdictButtons: View {
    @ObservedObject var review: ReviewModel
    let ctx: ReviewContext

    var body: some View {
        HStack(spacing: 6) {
            if ctx.review.verdict == .notReviewed {
                ViewThatFits(in: .horizontal) {
                    Text("Not reviewed yet").font(Theme.sans(11)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            button(.approved, "Approve", icon: "checkmark")
            button(.needsWork, "Needs work", icon: "pencil")
        }
    }

    private func button(_ v: ReviewStatus, _ title: String, icon: String) -> some View {
        let on = ctx.review.verdict == v
        let tint = v == .approved ? Theme.success : Theme.caution
        return Button { review.setVerdict(v) } label: {
            HStack(spacing: 4) {
                Image(systemName: on ? "\(icon).circle.fill" : "circle").font(.system(size: 10, weight: .semibold))
                Text(title).font(Theme.sans(11, .medium)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(on ? tint : Theme.body3)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? (v == .approved ? Theme.successBG : Color(hex: 0xF7EFDC)) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? Color.clear : Theme.fieldBorder))
        }
        .buttonStyle(.plain)
        .help(v == .approved ? "This rewrite is good as it is" : "This rewrite needs another round")
    }
}

/// The comment on the whole entry, after the senses (Review only).
struct EntryComment: View {
    @ObservedObject var review: ReviewModel

    /// The text lives in the store (CLT-only toolchain: no @State macro); every keystroke is saved and read back.
    private var comment: Binding<String> {
        Binding(get: { review.context?.review.comment ?? "" }, set: { review.setEntryComment($0) })
    }

    var body: some View {
        TextField("Comment on the whole entry", text: comment, axis: .vertical)
            .textFieldStyle(.plain).font(Theme.sans(13)).lineLimit(1...5)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.white))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.fieldBorder))
    }
}

/// One refined sense, set like a KE `.semb`: `1.` hanging, `[pattern] gloss (※ first clause …)` (a click opens the rest of
/// the note), a Watch out line with the ✗ forms, then the `▸` examples. Known senses fold to one line. The selected sense
/// shows Known and Make a card; with Review on, the feedback tools as well.
struct SenseCard: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var review: ReviewModel
    let rv: RefinedView
    let ctx: ReviewContext
    let section: RefinedEntry.Section
    let si: Int
    let sense: RefinedEntry.Sense

    private var id: String { ctx.entry.senseID(section, sense) }
    private var selected: Bool { review.selectedSenseID == id }
    private var change: SenseChange? { review.reviewOn ? ctx.diff?.changes[id] : nil }
    private var note: EntryReview.SenseNote { ctx.review.senses[id] ?? EntryReview.SenseNote() }
    private var known: Bool { review.isKnown(id) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(sense.displayNumber + (sense.isSubsense ? "" : "."))
                .font(KEStyle.snFont(KEStyle.em * (sense.isSubsense ? 0.83 : 0.9)))
                .foregroundStyle(known || sense.isSubsense ? KEStyle.secondary : KEStyle.text)
                .fixedSize()
                .padding(.trailing, 5)
                .frame(minWidth: sense.isSubsense ? 2 * KEStyle.em : KEStyle.em + 3, alignment: .leading)
                .accessibilityLabel("Sense " + sense.displayNumber)
            if known { knownLine } else { full }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9).fill(selected && !known ? Theme.accent.opacity(0.05) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected && !known ? Theme.accent : Color.clear, lineWidth: 2))
        .padding(.horizontal, -8).padding(.vertical, -5)
        .contentShape(Rectangle())
        .onTapGesture { review.selectSense(id) }
    }

    /// A known sense: its gloss on one line, and the mark to undo.
    private var knownLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            KEStyle.serif(sense.gloss, KEStyle.em).foregroundStyle(KEStyle.secondary).lineLimit(1)
            Spacer(minLength: 6)
            knownButton
        }
    }

    private var full: some View {
        let parts = LearningText.firstClause(LearningText.note(sense.note))
        let open = review.expandedNotes.contains(id) || parts.rest.isEmpty
        let shown = open ? [parts.head, parts.rest].filter { !$0.isEmpty }.joined(separator: parts.head.hasSuffix(".") ? " " : "; ") : parts.head
        let watch = LearningText.watchOut(sense.note)
        return VStack(alignment: .leading, spacing: 0.3 * KEStyle.em) {
            KEStyle.senseLine(sense, pattern: LearningText.pattern(sense.pattern, headword: ctx.entry.word),
                              register: LearningText.register(sense.register), note: shown, more: !open)
                .lineSpacing(KEStyle.lineSpacing).fixedSize(horizontal: false, vertical: true)
                .onTapGesture {
                    if !parts.rest.isEmpty { review.toggleNote(id) }
                    review.selectSense(id)
                }
                .help(parts.rest.isEmpty ? "" : (open ? "Fold the note" : "Read the whole note"))
            if sense.isPhraseGloss {
                (Text("closest word ").font(Theme.sans(11)).foregroundStyle(KEStyle.secondary)
                 + KEStyle.serif(LearningText.trimMeta(sense.closestWord), KEStyle.em, .medium).foregroundStyle(KEStyle.text)
                 + (LearningText.trimMeta(sense.meantMeaning).isEmpty ? Text("") : KEStyle.serif("  〔" + LearningText.trimMeta(sense.meantMeaning) + "〕", 13).foregroundStyle(KEStyle.secondary)))
                    .fixedSize(horizontal: false, vertical: true)
                    .help("No single Korean word maps 1-to-1 to this sense, so the gloss is a short phrase")
            }
            if !watch.isEmpty { watchOut(watch) }
            if let c = change { changeNote(c) }
            // Same indices as the file (picks and cards use them); a pipeline note posing as an example is not shown.
            ForEach(Array(sense.examples.enumerated()), id: \.offset) { i, raw in
                if let ex = LearningText.example(raw) {
                    VStack(alignment: .leading, spacing: 2) {
                        if change?.examplesAdded.contains(i) == true && change?.kind == .changed {
                            Text("New since your review").font(Theme.sans(10, .medium)).foregroundStyle(Theme.bannerText)
                        }
                        example(ex, i)
                    }
                }
            }
            if selected { actions }
            if review.reviewOn {
                responses
                feedback
            }
        }
    }

    /// "Watch out  ✗ attend to/at the wedding": the mistakes the note warns about, pulled out of it.
    private func watchOut(_ items: [String]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Watch out").font(Theme.sans(11, .semibold)).foregroundStyle(Theme.caution).fixedSize()
            FlowLayout(spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, w in
                    (Text("✗ ").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.caution)
                     + KEStyle.serif(w, 13).foregroundStyle(KEStyle.text).strikethrough(false))
                        .fixedSize()
                }
            }
        }
        .accessibilityLabel("Watch out: " + items.joined(separator: ", "))
    }

    /// A dictionary example (from NOAD or Korean–English) can be picked for a card; a click picks it (again: unpicks).
    private func example(_ ex: RefinedEntry.Example, _ i: Int) -> some View {
        let from = LearningText.dictionarySource(of: ex)
        let picked = review.pickedExample[id] == i
        return KEExampleView(page: rv.page, rv: rv, example: ex, headword: ctx.entry.word, key: RefinedView.choiceKey(si, sense.n, i))
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 5).fill(picked ? Theme.selectedRow : Color.clear))
            .padding(.horizontal, -4).padding(.vertical, -1)
            .contentShape(Rectangle())
            .onTapGesture {
                review.selectSense(id)
                guard from != nil else { return }
                review.pickedExample[id] = picked ? nil : i
            }
            .help(from == nil ? "" : (picked ? "Picked for a card · click to unpick" : "Pick this dictionary example for a card"))
    }

    /// Known and Make a card, on the selected sense only.
    private var actions: some View {
        let pickedIndex = review.pickedExample[id]
        return HStack(spacing: 12) {
            knownButton
            Button { makeCard() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "rectangle.stack.badge.plus").font(.system(size: 11))
                    Text("Make a card").font(Theme.sans(11, .medium))
                }
                .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .help("Opens the card editor with the front\(pickedIndex == nil ? "" : " and the example you picked"); you write the rest")
            Text(pickedIndex == nil ? "click a dictionary example to add it" : "with the picked example")
                .font(Theme.sans(10.5)).foregroundStyle(Theme.faint)
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private var knownButton: some View {
        Button { review.toggleKnown(id) } label: {
            HStack(spacing: 4) {
                Image(systemName: known ? "checkmark.circle.fill" : "circle").font(.system(size: 11))
                Text(known ? "Known" : "I know this").font(Theme.sans(11, .medium))
            }
            .foregroundStyle(known ? Theme.success : Theme.body3)
        }
        .buttonStyle(.plain)
        .help(known ? "Show this sense in full again" : "Fold this sense to one line")
    }

    private func makeCard() { review.makeCard(senseID: id) }

    private func changeNote(_ c: SenseChange) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(c.kind == .added ? "New since your review" : "Changed since your review: " + c.summary)
                .font(Theme.sans(11, .medium)).foregroundStyle(Theme.bannerText)
            if let g = c.glossBefore { (Text("gloss was ").foregroundStyle(Theme.muted) + Theme.mixed(g, 11).foregroundStyle(Theme.body3)).font(Theme.sans(11)) }
            if let p = c.patternBefore { (Text("pattern was ").foregroundStyle(Theme.muted) + Theme.mixed(p, 11).foregroundStyle(Theme.body3)).font(Theme.sans(11)) }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.selectedRow))
    }

    /// How each of the owner's feedback items was addressed, when the JSON says so: quiet, under the sense.
    @ViewBuilder private var responses: some View {
        let list = ctx.entry.responses(forSense: id, section: section, sense: sense)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if !note.isEmpty {
                    Text("You wrote: " + summary)
                        .font(Theme.sans(11)).foregroundStyle(Theme.muted).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(list.enumerated()), id: \.offset) { _, r in ResponseLine(text: r, label: "Response") }
            }
        }
    }

    private var summary: String {
        [note.tags.compactMap { FeedbackTag(rawValue: $0)?.label }.joined(separator: ", "), note.comment].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The selected sense: every tag and the comment field. Others: one quiet line with what was said, if anything.
    @ViewBuilder private var feedback: some View {
        if selected {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 6) {
                    ForEach(FeedbackTag.allCases, id: \.self) { tag in
                        let on = note.tags.contains(tag.rawValue)
                        Button { review.toggleTag(tag, senseID: id) } label: {
                            Text(tag.label).font(Theme.sans(11, .medium)).lineLimit(1)
                                .foregroundStyle(on ? (tag == .good ? Theme.success : Theme.caution) : Theme.body3)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(on ? (tag == .good ? Theme.successBG : Color(hex: 0xF7EFDC)) : Color.white))
                                .overlay(Capsule().stroke(on ? Color.clear : Theme.chipBorder))
                        }
                        .buttonStyle(.plain)
                    }
                }
                TextField("Comment on this sense", text: Binding(get: { review.senseNote(id).comment }, set: { review.setSenseComment($0, senseID: id) }), axis: .vertical)
                    .textFieldStyle(.plain).font(Theme.sans(12)).lineLimit(1...4)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.white))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.hairline))
            }
            .padding(.top, 4)
        } else if !note.isEmpty {
            (Text("Your feedback  ").font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
             + Theme.mixed(summary, 11).foregroundStyle(Theme.body3))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .help("Click the sense to change it")
        }
    }
}

/// The pipeline's answer to the owner's feedback, in a quiet line.
struct ResponseLine: View {
    let text: String
    let label: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "arrow.turn.down.right").font(.system(size: 9)).foregroundStyle(Theme.faint)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(Theme.sans(10, .semibold)).foregroundStyle(Theme.faint)
                Theme.mixed(RefinedEntry.readerText(text), 12).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Korean–English senses the rewrite left out, with the reason.
struct DroppedList: View {
    @ObservedObject var review: ReviewModel
    let ctx: ReviewContext

    var body: some View {
        let rows = review.droppedRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionCaption(text: "Left out of the rewrite")
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    Button { review.selectDropped(i) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Theme.mixed(row.ke, 12, .medium).foregroundStyle(Theme.body2)
                            if !row.reason.isEmpty { Theme.mixed(RefinedEntry.readerText(row.reason), 12).foregroundStyle(Theme.muted) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(review.selectedDropped == i ? Color(hex: 0xF6F8FC) : Theme.panelBox))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(review.selectedDropped == i ? Theme.accent : Theme.hairlineSoft,
                                                                          lineWidth: review.selectedDropped == i ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                    .id("dropped.\(i)")
                    .help(row.keys.isEmpty ? "Not found in the entry on the left" : "Show it on the left")
                }
            }
        }
    }
}

// MARK: Navigator

struct ReviewNavigatorView: View {
    @ObservedObject var review: ReviewModel

    var body: some View {
        let all = review.rows
        let c = review.counts
        let shown = review.filteredRows
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                SectionCaption(text: "Review")
                if all.isEmpty {
                    Text("No refined words here yet.").font(Theme.sans(12)).foregroundStyle(Theme.muted)
                } else {
                    Text(c.approved == 0 ? "\(all.count) refined words" : "\(c.approved) of \(all.count) approved. Nice pace.")
                        .font(Theme.sans(12)).foregroundStyle(Theme.body3)
                    ProgressBar(fraction: Double(c.approved) / Double(max(all.count, 1)))
                }
                filters(all, c)
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10)
            Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
            if shown.isEmpty && !all.isEmpty {
                Text("Nothing matches these filters.").font(Theme.sans(12)).foregroundStyle(Theme.muted).padding(16)
                Spacer()
            } else if all.isEmpty {
                Text("Use Refine or choose a folder of existing rewrites in Settings.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).padding(16).fixedSize(horizontal: false, vertical: true)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(shown) { row in
                                NavRow(row: row, current: row.word == review.word) { review.open(row.word) }.id(row.word)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .onChange(of: review.word) { _, w in withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(w) } }
                }
            }
            Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
            Text("j next · k previous").font(Theme.sans(11)).foregroundStyle(Theme.faint).padding(.horizontal, 16).padding(.vertical, 9)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.paper)
        .onAppear { review.reloadRows() }
    }

    private func filters(_ all: [ReviewRow], _ c: (notReviewed: Int, needsWork: Int, approved: Int)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 5) {
                chip("All \(all.count)", on: review.filter.status == nil) { review.filter.status = nil }
                chip("To review \(c.notReviewed)", on: review.filter.status == .notReviewed) { review.filter.status = review.filter.status == .notReviewed ? nil : .notReviewed }
                chip("Needs work \(c.needsWork)", on: review.filter.status == .needsWork) { review.filter.status = review.filter.status == .needsWork ? nil : .needsWork }
                chip("Approved \(c.approved)", on: review.filter.status == .approved) { review.filter.status = review.filter.status == .approved ? nil : .approved }
            }
            let rounds = ReviewNavigator.rounds(in: all)
            if rounds.count > 1 || all.contains(where: \.updatedSinceReview) {
                FlowLayout(spacing: 5) {
                    ForEach(rounds, id: \.self) { r in
                        chip(r, on: review.filter.round == r) { review.filter.round = review.filter.round == r ? nil : r }
                    }
                    if all.contains(where: \.updatedSinceReview) {
                        chip("Updated", on: review.filter.updatedOnly) { review.filter.updatedOnly.toggle() }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.sans(11, .medium)).lineLimit(1)
                .foregroundStyle(on ? Theme.bannerText : Theme.muted)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.selectedRow : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(on ? Color.clear : Theme.chipBorder))
        }
        .buttonStyle(.plain)
    }
}

struct NavRow: View {
    let row: ReviewRow
    let current: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                StatusGlyph(status: row.status)
                Theme.mixed(row.word, 13, current ? .semibold : .regular).foregroundStyle(Theme.ink).lineLimit(1)
                if row.updatedSinceReview {
                    Text("updated").font(Theme.sans(9, .medium)).foregroundStyle(Theme.bannerText)
                        .padding(.horizontal, 4).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 3).fill(Theme.selectedRow))
                }
                Spacer(minLength: 4)
                Text(row.roundLabel).font(Theme.sans(10)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(current ? Theme.selectedRow : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(row.word), \(row.roundLabel), \(row.status.label)")
    }
}

/// Not reviewed: an empty ring. Needs work: a half-filled amber ring. Approved: a green check. Never red.
struct StatusGlyph: View {
    let status: ReviewStatus
    var body: some View {
        ZStack {
            switch status {
            case .notReviewed:
                Circle().stroke(Theme.fieldBorder, lineWidth: 1.5)
            case .needsWork:
                Circle().stroke(Theme.caution.opacity(0.7), lineWidth: 1.5)
                Circle().trim(from: 0.5, to: 1).fill(Theme.caution.opacity(0.7)).rotationEffect(.degrees(0))
            case .approved:
                Circle().fill(Theme.success)
                Image(systemName: "checkmark").font(.system(size: 6, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: 11, height: 11)
        .help(status.label)
    }
}

struct ProgressBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hairline)
                Capsule().fill(Theme.success.opacity(0.75)).frame(width: max(0, g.size.width * fraction))
            }
        }
        .frame(height: 4)
    }
}

// MARK: Flow layout

/// Chips that wrap onto the next line when they run out of room.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height); width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            sv.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}
