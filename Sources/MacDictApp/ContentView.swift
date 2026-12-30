import AppKit
import MacDictKit
import SwiftUI

/// The reading screen: header (search + trail) · results rail · entry · "Your page" side panel.
struct ContentView: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject private var review: ReviewModel
    var focusSearchOnAppear = true

    init(model: ReaderModel, focusSearchOnAppear: Bool = true) {
        self.model = model
        self.review = model.review
        self.focusSearchOnAppear = focusSearchOnAppear
    }

    /// Your page is narrower in a small window so the entry keeps room to read (reading first).
    static func panelWidth(forWindowWidth w: CGFloat) -> CGFloat { w < 1240 ? 320 : 400 }

    /// The left rail: the results.
    static let railWidth: CGFloat = 220

    var body: some View {
        GeometryReader { g in layout(panelWidth: Self.panelWidth(forWindowWidth: g.size.width)) }
    }

    private func layout(panelWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            HeaderView(model: model, focusOnAppear: focusSearchOnAppear)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            DictionarySourceBar(query: model.isLoading ? "" : model.outcome?.query ?? "", session: model.onlineLookup, select: model.selectOnlineDictionary)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            localReadingArea(panelWidth: panelWidth)
                .opacity(model.onlineLookup == nil ? 1 : 0)
                .allowsHitTesting(model.onlineLookup == nil)
                .accessibilityHidden(model.onlineLookup != nil)
                .overlay {
                    if let lookup = model.onlineLookup {
                        OnlineDictionaryPane(session: lookup).id(ObjectIdentifier(lookup))
                    }
                }
        }
        .onChange(of: review.compareOn) { if model.onlineLookup != nil { model.showLocalDictionaries() } }
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder
    private func localReadingArea(panelWidth: CGFloat) -> some View {
        if review.compareOn {
            CompareLayout(model: model, review: review)
        } else {
            HStack(spacing: 0) {
                ResultRail(model: model)
                    .frame(width: Self.railWidth)
                Rectangle().fill(Theme.hairlineSoft).frame(width: 1)
                EntryPane(model: model)
                    // minWidth 0: nothing inside the entry column may widen it past the window.
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                Rectangle().fill(Theme.hairline).frame(width: 1)
                SidePanel(model: model)
                    .frame(width: panelWidth)
                    .environment(\.panelIsNarrow, panelWidth < 400)
            }
        }
    }
}

// MARK: Header

struct HeaderView: View {
    @ObservedObject var model: ReaderModel
    var focusOnAppear: Bool
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 24) {
            Text("MacDict")
                .font(Theme.serif(17, .semibold))
                .tracking(0.2)
                .frame(width: 196, alignment: .leading)
            searchField
                .frame(maxWidth: 560)
            TrailBar(model: model)
            Spacer(minLength: 0)
            CompareButton(review: model.review) { model.toggleCompare() }
            HistoryButton(model: model, history: model.history)
            Button { model.notYet("Kept words") } label: {
                Text("Kept").font(Theme.sans(13, .medium)).padding(.horizontal, 14).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.fieldBorder))
            }
            .buttonStyle(.plain)
            .help("Words you keep appear here (next milestone)")
        }
        .padding(.horizontal, 24)
        .frame(height: 52)
        .onAppear { if focusOnAppear { searchFocused = true } }
        .onChange(of: model.focusSearchToken) {
            searchFocused = true
            // Select the current word so typing replaces it, as in other Mac apps' search fields.
            DispatchQueue.main.async { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
            TextField("Look up a word", text: $model.searchText)
                .textFieldStyle(.plain)
                // One font for both scripts keeps Hangul and Latin on the same baseline.
                .font(Theme.sans(15))
                .focused($searchFocused)
                .onSubmit { model.submitSearch() }
                .accessibilityLabel("Look up a word")
            if model.isLoading { ProgressView().controlSize(.small).scaleEffect(0.7) }
            Text("⌘K").font(Theme.sans(11, .medium)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.fieldBorder))
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.white))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.fieldBorder))
    }
}

/// The toolbar button for Compare mode (also View ▸ Compare Mode, ⌘\\).
struct CompareButton: View {
    @ObservedObject var review: ReviewModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.split.2x1").font(.system(size: 12, weight: .medium))
                Text("Compare").font(Theme.sans(13, .medium))
            }
            .foregroundStyle(review.compareOn ? Theme.bannerText : Theme.ink)
            .padding(.horizontal, 12).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 10).fill(review.compareOn ? Theme.selectedRow : Theme.white))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(review.compareOn ? Theme.accent.opacity(0.4) : Theme.fieldBorder))
        }
        .buttonStyle(.plain)
        .help("Compare the original with the refined rewrite, side by side (⌘\\)")
        .accessibilityLabel("Compare mode")
    }
}

/// The top bar's History dropdown (also Go ▸ History, ⌘Y). The same in every view.
struct HistoryButton: View {
    let model: ReaderModel
    @ObservedObject var history: HistoryModel

    var body: some View {
        Button { model.toggleHistory() } label: {
            HStack(spacing: 6) {
                Image(systemName: "clock").font(.system(size: 12, weight: .medium))
                Text("History").font(Theme.sans(13, .medium))
            }
            .foregroundStyle(history.isOpen ? Theme.bannerText : Theme.ink)
            .padding(.horizontal, 12).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 10).fill(history.isOpen ? Theme.selectedRow : Theme.white))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(history.isOpen ? Theme.accent.opacity(0.4) : Theme.fieldBorder))
        }
        .buttonStyle(.plain)
        .help("Every word you looked up, by day (⌘Y)")
        .accessibilityLabel("History")
        .popover(isPresented: Binding(get: { history.isOpen }, set: { if !$0 { history.close() } }), arrowEdge: .bottom) {
            HistoryPanel(history: history)
        }
    }
}

/// fault › 결함 › 흠   Back ←   (long trails fold: fault › … 3 › 흉 › 결점)
struct TrailBar: View {
    @ObservedObject var model: ReaderModel

    var body: some View {
        let items = model.trail.displayItems
        if items.count > 1 {
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
                    if offset > 0 { Text("›").foregroundStyle(Theme.muted) }
                    switch item {
                    case .step(let index, let query, let isCurrent):
                        if isCurrent {
                            Text(query).font(Theme.word(13, .medium, for: query)).foregroundStyle(Theme.ink)
                        } else {
                            Button { model.jump(to: index) } label: {
                                Text(query).font(Theme.word(13, for: query)).foregroundStyle(Theme.muted)
                            }
                            .buttonStyle(.plain)
                        }
                    case .folded(let indices):
                        Menu {
                            ForEach(indices, id: \.self) { i in
                                Button("\(i + 1)  \(model.trail.steps[i].query)") { model.jump(to: i) }
                            }
                        } label: {
                            Text("… \(indices.count)").font(Theme.sans(12, .medium)).foregroundStyle(Theme.ink)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.white))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.fieldBorder))
                    }
                }
                Button { model.back() } label: {
                    Text("Back ←").font(Theme.sans(12, .medium)).foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .help("Back (⌘[)")
                .padding(.leading, 4)
            }
            .font(Theme.sans(13))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Lookup trail")
        }
    }
}
