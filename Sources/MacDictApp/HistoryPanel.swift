import MacDictKit
import SwiftUI

/// History (⌘Y): the dropdown under the top bar's History button, grouped by day. Searchable, keyboard-friendly;
/// one click opens the word and closes the dropdown.
struct HistoryPanel: View {
    @ObservedObject var history: HistoryModel
    static let size = CGSize(width: 300, height: 440)
    private enum Field { case search, list }
    @FocusState private var focus: Field?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            searchField.padding(.horizontal, 12).padding(.bottom, 8)
            if history.paused { pausedNote.padding(.horizontal, 12).padding(.bottom, 8) }
            Rectangle().fill(Theme.hairlineSoft).frame(height: 1)
            content
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .environment(\.colorScheme, .light)
        .focusable()
        .focused($focus, equals: .list)
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { history.move(1); return .handled }
        .onKeyPress(.upArrow) { history.move(-1); return .handled }
        .onKeyPress(.return) { history.openSelected(); return .handled }
        .onKeyPress(.escape) { history.escape(); return .handled }
        .onAppear { focus = .search }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("History")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("History").font(Theme.sans(13, .semibold))
            Spacer(minLength: 0)
            Text(history.total == 0 ? "" : history.total == 1 ? "1 entry" : "\(history.total) entries")
                .font(Theme.sans(11)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
            TextField("Search history", text: $history.query)
                .textFieldStyle(.plain).font(Theme.sans(13))
                .focused($focus, equals: .search)
                .onSubmit { history.openSelected() }
                // Arrow keys move through the list even while the cursor is in the search field.
                .onKeyPress(.downArrow) { history.move(1); return .handled }
                .onKeyPress(.upArrow) { history.move(-1); return .handled }
                .onKeyPress(.escape) { history.escape(); return .handled }
                .accessibilityLabel("Search history")
            if !history.query.isEmpty {
                Button { history.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Theme.faint)
                }.buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.white))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.fieldBorder))
    }

    private var pausedNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.circle").font(.system(size: 12)).foregroundStyle(Theme.caution)
            Text("History is paused. New lookups are not added.").font(Theme.sans(11)).foregroundStyle(Theme.body3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { history.setPaused(false) } label: { Text("Resume").font(Theme.sans(11, .medium)).foregroundStyle(Theme.accent) }
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panelBox))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.hairline))
    }

    @ViewBuilder private var content: some View {
        if history.groups.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(history.total == 0 ? "Nothing here yet." : "Nothing matches.").font(Theme.sans(13)).foregroundStyle(Theme.body3)
                Text(history.total == 0
                     ? "Words you look up appear here, by day. Only the word is kept, never the entry."
                     : "Try another search.")
                    .font(Theme.sans(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.top, 18)
            Spacer(minLength: 0)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                        ForEach(history.groups) { group in
                            SectionCaption(text: group.label).padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 2)
                            ForEach(group.entries) { e in
                                HistoryRow(history: history, entry: e, selected: history.selectedID == e.id).id(e.id)
                            }
                        }
                    }
                    .padding(.horizontal, 4).padding(.bottom, 10)
                }
                .scrollIndicators(.never)
                .onChange(of: history.selectedID) {
                    if let id = history.selectedID { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) } }
                }
            }
        }
    }
}

private struct HistoryRow: View {
    @ObservedObject var history: HistoryModel
    let entry: HistoryEntry
    let selected: Bool

    var body: some View {
        let sets = history.sets
        Button { history.open(entry) } label: {
            HStack(spacing: 6) {
                Theme.mixed(entry.displayHeadword, 14).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                if sets.hasNote(entry) { mark("note.text", "has a note") }
                if sets.hasCard(entry) { mark("rectangle.stack", "has a card") }
                if sets.isStudied(entry) { mark("checkmark.circle", "studied") }
                if let r = history.refinedBadge(entry) {
                    Text(r.text).font(Theme.sans(9, .medium)).foregroundStyle(Theme.muted)
                        .padding(.horizontal, 5).frame(height: 15)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.chipBorder))
                        .help(r == .refined ? "Has a refined entry" : "Rewritten automatically")
                }
                if entry.count > 1 {
                    Text("×\(entry.count)").font(Theme.sans(11).monospacedDigit()).foregroundStyle(Theme.faint)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.selectedRow : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(history.detail(entry))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(sets))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func mark(_ symbol: String, _ help: String) -> some View {
        Image(systemName: symbol).font(.system(size: 10.5)).foregroundStyle(Theme.muted).help(help)
    }

    private func label(_ sets: HistoryBadgeSets) -> String {
        var bits = [entry.displayHeadword]
        if sets.hasNote(entry) { bits.append("has a note") }
        if sets.hasCard(entry) { bits.append("has a card") }
        if sets.isStudied(entry) { bits.append("studied") }
        if let r = history.refinedBadge(entry) { bits.append(r.text) }
        if entry.count > 1 { bits.append("\(entry.count) times") }
        return bits.joined(separator: ", ")
    }
}
