import MacDictKit
import SwiftUI

/// Exact headwords and homonyms per dictionary (top 3, "Show all N"), then the folded
/// "Starts with" group. Prefix matches never mix into the exact results.
struct ResultRail: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel

    init(model: ReaderModel) {
        self.model = model
        self.page = model.page
    }

    var body: some View {
        VStack(spacing: 0) {
            results
            // design/Main: the difficulty legend sits at the foot of the rail (AI estimate, hideable).
            DifficultyLegend(page: page)
                .padding(.leading, 34).padding(.trailing, 22).padding(.bottom, 18).padding(.top, 10)
        }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let outcome = model.outcome {
                    ForEach(outcome.groups) { group in
                        groupView(group, outcome: outcome)
                    }
                    // A very long entry's outline right under the results (design/edge/LongEntry).
                    if page.isLongEntry, model.activePhrase == nil, !outcome.isEmpty {
                        EntryOutlineView(model: model, page: page)
                    }
                    // Dictionaries searched without a result still get their caption, so the rail
                    // never looks blank (No entry, or English after "Search “went” exactly").
                    ForEach(outcome.searched.filter { d in !outcome.groups.contains { $0.dictionary == d } }, id: \.self) { d in
                        VStack(alignment: .leading, spacing: 2) {
                            SectionCaption(text: d.displayName).padding(.horizontal, 10).padding(.bottom, 6)
                            Text(outcome.request.exactOnly ? "No exact entry" : "No entry")
                                .font(Theme.sans(13)).foregroundStyle(Theme.muted)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                        }
                    }
                    if outcome.routing == .korean && outcome.request.dictionaries == nil && !outcome.isEmpty {
                        // (On a No-entry page the main pane already offers "Open in Korean–English".)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Korean words search the Korean dictionary only.")
                                .font(Theme.sans(11)).foregroundStyle(Theme.muted).lineSpacing(2)
                            Button("Open in Korean–English") { model.openInKoreanEnglish() }
                                .buttonStyle(.plain).font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent)
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, -10)
                    }
                    if outcome.request.dictionaries != nil {
                        Button("Back to the usual dictionaries") { model.backToDefaultDictionaries() }
                            .buttonStyle(.plain).font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10)
                    }
                    if !outcome.alsoFormOf.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            SectionCaption(text: "Also a form of").padding(.horizontal, 10).padding(.bottom, 4)
                            ForEach(outcome.alsoFormOf, id: \.self) { word in
                                Button { model.lookUpFromEntry(word) } label: {
                                    Text(word).font(Theme.word(14, for: word)).foregroundStyle(Theme.body2)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if !outcome.relatedEntries.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            SectionCaption(text: "See also").padding(.horizontal, 10).padding(.bottom, 4)
                            ForEach(outcome.relatedEntries, id: \.self) { word in
                                Button { model.lookUpFromEntry(word) } label: {
                                    Text(word).font(Theme.word(14, for: word)).foregroundStyle(Theme.body2)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if !outcome.startsWith.isEmpty {
                        startsWith(outcome)
                    }
                }
            }
            // Narrow content (a No-entry rail) must not be centered in the scroll view.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 20)
            .padding(.leading, 24)
            .padding(.trailing, 12)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.never)
    }

    @ViewBuilder
    private func groupView(_ group: ResultGroup, outcome: LookupOutcome) -> some View {
        let expanded = model.expandedGroups.contains(group.dictionary)
        let rows = expanded ? group.items : group.visibleItems
        VStack(alignment: .leading, spacing: 2) {
            SectionCaption(text: group.dictionary.displayName)
                .padding(.horizontal, 10).padding(.bottom, 6)
            ForEach(rows) { item in
                RailRow(item: item, selected: item.id == model.selectedItem?.id) { model.select(item) }
            }
            if group.hasMore {
                Button(expanded ? "Show fewer" : group.moreLabel) { model.toggleGroup(group.dictionary) }
                    .buttonStyle(.plain)
                    .font(Theme.sans(12))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10).padding(.vertical, 6)
            }
        }
    }

    private func startsWith(_ outcome: LookupOutcome) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionCaption(text: "Starts with \(outcome.query)").padding(.horizontal, 10).padding(.bottom, 4)
            Button {
                model.startsWithExpanded.toggle()
            } label: {
                Text(model.startsWithExpanded
                     ? "▾ \(outcome.startsWith.count) more"
                     : "▸ \(outcome.startsWith.count) more (\(outcome.startsWith.first ?? "")…)")
                    .font(Theme.sans(13)).foregroundStyle(Theme.accent).lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            if model.startsWithExpanded {
                ForEach(outcome.startsWith, id: \.self) { word in
                    Button { model.lookUpFromEntry(word) } label: {
                        Text(word).font(Theme.word(13, for: word)).foregroundStyle(Theme.body2)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct RailRow: View {
    let item: ResultItem
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Theme.mixed(label, 14, selected ? .medium : .regular)
                    .foregroundStyle(selected ? Theme.ink : Theme.body2)
                if let pos = item.partOfSpeech {
                    Text(pos).font(Theme.word(13, for: pos)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.selectedRow : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.gloss)
    }

    private var label: String {
        var s = item.headwordWithSuperscript
        if let h = item.hanja, item.dictionary != .english { s += " (\(h))" }
        return s
    }
}

/// design/edge/LongEntry: the outline of a very long entry by part of speech (and its phrase blocks), with the
/// studied progress and a way back to where you stopped.
struct EntryOutlineView: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var page: PageModel

    var body: some View {
        let outline = page.outline
        let studied = page.studiedCount
        VStack(alignment: .leading, spacing: 2) {
            SectionCaption(text: "Outline · \(page.senses.count) senses").padding(.horizontal, 10).padding(.bottom, 4)
            ForEach(outline.rows) { row in
                let current: Bool = {
                    switch row.target {
                    case .section(let pos): return pos == page.currentSectionPos
                    case .block(let i): return page.isCurrentBlock(i)
                    }
                }()
                Button {
                    switch row.target {
                    case .section(let pos): model.jumpToSection(pos: pos)
                    case .block(let i): model.jumpToBlock(i)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(row.name).font(Theme.sans(13)).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(row.detail).font(Theme.sans(13)).foregroundStyle(Theme.muted).fixedSize()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(current ? Theme.selectedRow : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let f = EntryOutline.progressFraction(studied: studied, total: page.senses.count) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3).fill(Theme.hairlineSoft)
                        RoundedRectangle(cornerRadius: 3).fill(Theme.gotIt).frame(width: max(6, g.size.width * f))
                    }
                }
                .frame(height: 6)
                .padding(.horizontal, 10).padding(.top, 12)
                .accessibilityLabel("\(studied) of \(page.senses.count) senses studied")
            }
            Text(EntryOutline.progressText(studied: studied, total: page.senses.count))
                .font(Theme.sans(11)).foregroundStyle(Theme.body3).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.top, 6)
            if let r = page.resumeSense {
                Button { model.jumpToSense(r) } label: {
                    Text("Pick up at \(page.studyLabel(r)) →").font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent).lineLimit(1)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10).padding(.top, 4)
                .help("Scrolls to the first sense after the ones you marked studied.")
            }
        }
    }
}

/// "DIFFICULTY · Hide / AI estimate · a hint, not a grade" and the six dots (design/Main). Shown only when the
/// estimate is on the entry; absent without an API key.
struct DifficultyLegend: View {
    @ObservedObject var page: PageModel

    var body: some View {
        if page.difficultyShown {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    SectionCaption(text: "Difficulty")
                    Spacer()
                    Button("Hide") { page.showDifficulty = false }.buttonStyle(.plain).font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent)
                        .help("Hide the difficulty dots (Settings turns them back on)")
                }
                Text("AI estimate · a hint, not a grade").font(Theme.sans(11)).foregroundStyle(Theme.muted).padding(.top, -4)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(DifficultyLevel.allCases, id: \.rawValue) { level in
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: level.hex)).frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 1))
                            Text(level.shortLabel).font(Theme.sans(11)).foregroundStyle(Theme.body3).lineLimit(1).help(level.longLabel.prefix(1).uppercased() + level.longLabel.dropFirst())
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Difficulty legend, AI estimate")
        } else if page.aiReference.isSetUp, !page.showDifficulty, page.difficulty != nil, !page.difficultyStale {
            HStack(spacing: 4) {
                Text("Difficulty dots hidden ·").font(Theme.sans(11)).foregroundStyle(Theme.muted)
                Button("Show") { page.showDifficulty = true }.buttonStyle(.plain).font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
